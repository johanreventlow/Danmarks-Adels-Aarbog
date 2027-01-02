# Beslutninger

Kun ikke-oplagte arkitektur-/design-valg. Detaljer i changelog + memory.

## BESLUTTET: de læste ord til et gods eller et embede står i importens autorisation (#883, 7b L3, 2027-01-02)

- **Hvad:** Trinnet `forhold` får ord, der står i bogens forslag, som steder i teksten. En rolle eller periode, der er læst i sammenhængen (»s.å.«), står ikke i forslaget og kan ikke
  klippes. Den sendes derfor selv i payloaden. Det afviger fra designets »payloaden bærer aldrig ordene«.
- **Prisen:** Ordene bliver i `private.reimport_authorization.authorized_elements`. Den dækkes kun for kilder, der er mærket sletbare. DAA 2018-20 er ikke mærket, så efter »Slet helt« af en
  person står de læste ord tilbage dér, som resten af bogens tekst gør. Kun systemet kan læse tabellen, og trinnet skriver kun om døde.
- **Grænsen:** Står værdien som hele ord i forslaget, afvises den (`TILLAEG_LAEST_STAAR_I_TEKSTEN`). Bindingen gemmer kun dens sum, og kvittering og hændelse rummer ingen ord.
- **Samme forhold skrives ikke to gange.** Har personen i forvejen et forhold til målet med samme rolle og periode, stopper udgivelsen (`TILLAEG_FORHOLD_FINDES`), også når perioden er skrevet
  anderledes (»1712-31« og »1712–1731«), og når redaktøren siden har rettet forholdet: bogens udsagn står stadig på det. Den hellere stopper end skriver dobbelt; et menneske afgør det.
- **Navnet på et nyt gods eller en ny organisation** dækkes aldrig. Det er allerede klassificeret som noget, der bliver.
- **Et nyt gods er låst for redaktøren, til fristen er udløbet.** `red_saet_estate`, `red_flyt_estate_relation` og `red_sammenlaeg_estate` afviser med `ESTATE_IMPORT_AABEN`, så en fortrydelse
  ikke løber ind i hendes rettelser. Rolle og periode på et enkelt forhold kan hun rette med det samme.

## BESLUTTET: den samlede plan: gør importerne færdige, gør klar til flere slægter, prøv metoden på én slægt mere, og vælg så retning (projektejeren, 2027-01-02)

> Projektejeren bad 29/12 om en vurdering af, om projektet burde skrives om fra grunden, og 30/12 om én samlet plan, før der kodes mere. Claude og Codex vurderede
> hver for sig, at systemet skal udvikles gradvist og ikke skrives om.

- **Ambitionen** (ordlyd godkendt 2026-12-31): »Gå på opdagelse i Danmarks adelsslægter, og se, hvordan mennesker, steder og ting hænger sammen. Måske også med dig.«
  »Er vi i familie?« er én indgang blandt flere. At oplysningerne kan følges tilbage til bøgerne, er forudsætningen og ikke overskriften.
- **Målet for det næste arbejde:** bevis for, at metoden holder. En lille slægt mere fra DAA 1929 eller 1948 skal kunne komme ind uden ny kode. Valget mellem en
  fremvisning for foreningen og flere slægter tages bagefter.
- **Rækkefølgen** følger [roadmappets](evidensbaseret-genimport/roadmap.md) »Før en ny stamtavle begynder« og ændrer den ikke:
  1. *Gør de tre importer færdige* (punkt 1). 7b's øvrige oplysninger (L2) og Reventlows præsenslister er i prod (`database-historik.md` §142 og §138). Tilbage står 7b's
     godser og embeder (L3) og de samme tillæg for Bardenfleth og Ahlefeldt, for Ahlefeldt også de fødsler og dødsfald, importen holdt tilbage. Færdigt, når oplysninger,
     godser og embeder fra alle tre bøger står på siderne med kilde, og mindst ét tillæg er prøvet fortrudt på en kopi af prod.
  2. *Gør klar til flere slægter* (punkt 2 og 3): først den faste godkendelsesprøve, så genkendelsen på tværs af slægter. Færdigt, når prøven fanger fejl, der er lagt ind
     med vilje, og web, app og database giver samme svar på, hvem der er samme person.
  3. *Gentagelsesprøven* (punkt 4) med en lille slægt, så den måler metoden og ikke størrelsen. Fire tal skrives ned: projektejerens timer, antal afgørelser, antal
     kørsler og antal fejl, den faste prøve fangede. Projektejeren valgte 2027-01-02 **Wonsfleth fra DAA 1929** (stamtavlen begynder på trykt side 285): lille, samme
     bog som Ahlefeldt, og navnet nævnes i Ahlefeldts poster, så genkendelsen på tværs af slægter også prøves. Falkenskiold (DAA 1929, s. 241) er reserve, hvis
     opstillingen afviger. Siderne er ikke læst; de skal først på allowlisten i `ocr_forbered.py`, og importen kræver sit eget ja.
  4. *Vælg retning* ud fra tallene: flere slægter, en fremvisning for foreningen, genstande og artikler, eller stop. Først her afgøres, om importens styring skal skrives ny.
- **Ved siden af** løber Redaktionen (designet 2026-12-23) og web, stamtræ, kort og hastighed. Projektejeren vil se det nye kort og stamtræ i prod snarest; de venter ikke
  på trinnene, og fejl i dem rettes med det samme.
- **Søgning i biografierne** (#132, ja til retningen 2027-01-02): den kommer efter de databaseændringer, der står i kø; man finder kun tekster, man i forvejen må læse, så
  nulevende er beskyttet som i dag; og ved lanceringen kræver den login. Intet bygges nu.
- **Tre regler for arbejdet:** databaseændringer kommer i prod én ad gangen i fast rækkefølge; et trin er først færdigt, når det gamle, det afløser, er fjernet eller har
  en slutdato; og importprogrammet skrives ikke nyt før trin 4.
- **Stikprøven af Ahlefeldt og Bardenfleth** (2026-12-31) er taget, mens Ahlefeldt endnu kunne fortrydes samlet: 110 poster fra Ahlefeldt blev læst blindt fra
  sidebillederne og holdt op mod en kopi af prod, og Bardenfleths forbindelser blev gennemgået. Ingen forkerte forbindelser; 22 børn i 10 søskendeflokke i Ahlefeldt
  mangler deres mor, fordi importen kun bruger underoverskrifter. Projektejeren beholder importen. Facit ligger i det private kilderepo og er første del af den faste
  godkendelsesprøve; hullet skal lukkes, før næste bog af samme form.
- **Døre, der holdes åbne** (projektejeren 2026-12-30): projektet skal senere kunne handle om genstande (malerier, kunstgenstande, gravsten), bøger og artikler og om
  medlemmers egne bidrag. Intet bygges til det nu. Derfor: menuen og nye opslag må ikke kun kunne begynde ved en person eller en slægt; hvert gods bliver sin egen post;
  og når synlighedsreglerne samles, bygges de som ét svar på »må denne læser se denne post?«, så en kreds kan føjes til.
- **Samme person** (projektejeren 2027-01-02): hver bogs post bliver stående, og posterne kobles; de lægges ikke sammen for altid, for en forkert sammenlægning er svær
  at skille ad, og den enkelte bogs post skal kunne rettes. Reglen for, hvem der hører sammen, skrives ét sted, som web, app og database alle følger. Det bygges i trin 2.
- **Ikke afgjort med planen:** genstande som ny slags post, og en betalt Supabase-plan, som tages op igen efter gentagelsesprøven (projektejeren: »måske efter
  prøven«). Gratis adgang er afgjort 2026-12-23 (forside og smagsprøve; åbent er kun, hvem der er med, og hvordan foreningens medlemmer får adgang). Hver
  databaseændring og hver import kræver fortsat projektejerens ja. Eksport til GEDCOM er nedprioriteret (2026-12-30).
- *Fravalgt:* en omskrivning fra grunden. Datamodellen, Supabase, slægtskabsberegningen, bøgernes læseregler og testene bevares. De svage steder (importens styring,
  afgørelsen af samme person i både database og apps, og appenes direkte læsning af tabeller) tages ét ad gangen.
- **Adgangskravene i roadmappet:** posten er en rækkefølge og ikke en plan for implementering. Hvert trin får sin egen plan med færdigbevis og review-budget, før det bygges.

## Slægternes fil på Vercel venter, og redaktøren får også udsnittet (2027-01-02, #622)

- **Filen bygges ikke nu.** Projektejeren er foreløbig den eneste bruger, og en gemt kopi hjælper mest, når mange gæster deler den. Designet
  (`docs/superpowers/specs/2027-01-02-slaegtens-fil-vercel-622-design.md`) tages op, når siden får rigtige gæster.
- **Redaktøren henter også kun slægten** på slægtens side og kort. Før var hun undtaget, så den, der brugte siden, mærkede ingen forskel.
  Resten hentes bagefter i baggrunden, fordi hendes personsider bruger hele registret.

## Portrætterne fra Ahlefeldts og Bardenfleths stamtavler indlæses som Reventlows (2027-01-02)

- **Ønsket (projektejeren 2/1):** portrætterne i DAA 1929 (25) og DAA 1948 (6) skæres ud uden billedtekst og kobles til de rigtige personer.
- **Samme regler som for 2018-20 (2026-11-24):** synlige med status »ukendt« rettighed, skjult når ikke alle afbildede er koblet, og skjult for gæster, når personen ikke er
  offentlig. Alle findes igen på `original_filnavn LIKE 'daa-1929-s%'` og `'daa-1948-s%'`.
- **Koblingen sker på bogens postnøgle,** og ægtefæller uden egen post findes gennem den, de er gift med, og deres årstal i stamtavlen. Passer årene ikke, spørger programmet.
  Basen har intet dødsår på de indgiftede fra de to importer, så alle 13 blev koblet på navn i en svarfil (`database-historik.md` §144).
- **Kun plancher på allowlisten.** Plancherne har intet sidetal, så kreditlinjen siger »planche ved s. N«. De 6 våbentavler er ikke med.
- **Samme indlæsningsprogram** (`R/billeder-2018-20-load.R`) læser nu også andre udgavers manifest. Billeder, liste og manifest ligger kun i det private kilderepo.

## BESLUTTET: køn, som Claude har læst i bogen, må bruges (projektejeren, 2027-01-02)

- **Gælder** personerne fra Ahlefeldt (1929) og Bardenfleth (1948) og kommende bøger efter samme regel (issue #1012). Det ændrer reglen for 7b om, at modellen ikke udtrækker køn (2026-12-07, punkt 7).
- **Reglen** (`tools/koen/koen_fordeling.py`): kønnet sættes, når bogens ord viser det, eller når en anden person med samme fornavn har samme køn efter bogens ord. To gæt støtter ikke hinanden.
  Bruges fornavnet af begge køn, sættes intet.
- **Ægtefællerne** følger novemberreglen: alle ægtefæller skal have samme, kendte køn.
- **Aldrig:** et køn, der allerede står, ændres ikke, og en person, der kan være nulevende, sættes ikke af reglen. Uenighed og manglende støtte kommer på en liste til projektejeren.
- **De 35 uden støtte** er gennemset samme dag og sættes: 34 af projektejeren, og den sidste, fordi bogen viser, at mor og mormor har samme navn.
- *Forbehold:* både læsningen og stikprøven (110 af 110 ens) er lavet af Claude, så enkelte fejl kan slippe igennem.
- Fremgangsmåde og forslaget til nye bøger: `docs/runbooks/2027-01-02-koen-fra-boegerne.md`. Intet er kørt i databasen endnu.

## BESLUTTET: et våben kan sættes på en person, med eller uden efterkommerne i mandslinjen (projektejeren, 2027-01-02)

- **Hvorfor:** Hos Ahlefeldt følger våbnene ikke linjerne. DAA 1929 s. 19-21 giver flere grene inden for samme linje hver sit våben.
- **Regel:** Personens eget våben vises først, derefter det nærmeste opad i mandslinjen, så linjens og til sidst slægtens. Mandslinjen er den samme som for slægtsnavnet (2026-12-30): ikke
  gennem døtre, adoption, omstridt slægtskab eller en anden slægt. Et våben, der kun gælder personen, standser ikke arven fra længere oppe.
- **Form:** En relation fra personen til våbnet med rollen `vaaben` (også efterkommerne) eller `vaaben_personligt` (kun personen). Ingen ny tabel og ingen ny skrivefunktion: `red_relation` og
  `red_slet_relation` har i forvejen historik og fortryd. Har en person flere, gælder det nyeste.
- **Anon-grant:** `public_personvaaben()` er åben for gæster, fordi våbnet er en del af den offentlige side. Den kører i databasen, fordi en gæst kun henter en del af slægten og ikke kan
  følge mandslinjen selv. Den tager intet input og nævner kun personer og slægter, kalderen kan se. Svaret vokser kun med de våben, redaktionen sætter (1.000 arvinger: 15 kB, 0,1 s).
- **Foreløbigt:** Kilde og side gemmes ikke ved våbnet, som ved slægtens og linjens våben. En besidderrække (Ahlefeldt-Dehn) sættes person for person med »kun personen«.
- På web viser personsiden fortsat intet våben hos en person med flere slægter.

## BESLUTTET: våbnet står i blæk ved en person og i farve, hvor slægten er emnet (projektejeren, 2027-01-01)

- **Regel:** På forsidens personkort og i slægtsbjælken tegnes det lille våben i årbogstonen. Slægtsregistret, personsidens slægtskort og våbensiden viser fuld farve.
- **Hvorfor:** Bordeaux er designsystemets eneste accentfarve, og våbnet gentages på næsten hvert kort. I farve trak det blikket væk fra navn og portræt.
- **Sort skal være mørkest.** DAA tegner sorte figurer mørkegrå (`#3c3c3c`). Portrætternes filter gjorde dem lige så lyse som rød, og rød og blå næsten ens. Små våben har derfor egen
  kurve og egne vægte (`VAABENBLAEK` i `packages/feed/src/aarbogsfoto.ts`): sort < rød < blå < guld < hvid. Portrætternes tone er uændret.
- **Fravalgt efter prøver på forsiden:** dæmpede farver og årbogstone med farvestrejf (rød og blå konkurrerer med bordeaux), ensfarvet beige (utydelig), kobberstik og heraldisk skravering
  (går i stykker i 42 px) og 50 px (lange navne knækker på telefon).
- **Mobilappen** viser stadig farve. Dens filter kan ikke bruge samme kurve og skal have sin egen udgave.

## BESLUTTET: kortets valg i adressen, et sted som start, og ægtefæller i slægtens søgning (projektejeren, 2027-01-02)

- **Kortets valg må stå i adressen** (slægter, periode, en persons aner), så et kort kan deles, og Tilbage virker. **»Dine aner« kommer aldrig med i linket,** for det ville afsløre, hvem
  man selv er i slægten. Valgene er query-parametre (ingen nye crawlbare adresser). Ikke bygget endnu.
- **Ægtefæller uden egen slægt tæller med,** når søgningen afgrænses til en slægt. Sådan er det bygget.
- **Et sted kan blive en egen start:** søgefeltet finder også steder og godser, og et sted får sin egen side (#652). Først når godser og embeder er lagt ind, og gentagelsesprøven er overstået.
- **En periode bliver ikke en indgang.** Den er fortsat et filter på kortet.

## BESLUTTET: kortet på web og mobil viser alle slægter, valgte slægter eller en persons aner (projektejeren, 2027-01-02)

- **»Viser«** er kortets ene valg: alle slægter, op til fire slægter eller en persons egne steder, aner eller aner med familier. Det kan altid ses og nulstilles.
- **Alle slægter begynder roligt** med tal pr. landsdel og godserne først. Et tryk på en landsdel holder fast i den, og byernes navne er holdepunkter. Et tal på kortet er
  altid antal steder.
- **Perioden ændrer aldrig, hvilke slags oplysninger der vises.** Steder uden årstal står nedtonet; det følger 2026-12-07.
- **Våbnene står på kortet,** når der er valgt slægter eller aner. Vælges flere slægter, står der, hvor og hvordan de mødes.
- **Et steds panel** begynder med læserens egen forbindelse til stedet. Et gods viser ejerslægterne over tid med våben og synlige huller.
- **Intet skjules i stilhed** betyder, at kortet siger til, når det selv udelader noget. Det, læseren har valgt fra, nævnes ikke.
- **En persons kort** begynder med egne steder fra personens side og med anerne fra »Dine aner«. Steder uden for Danmark har egen linje.
- *Hvorfor:* kortet kan ikke læses med alle steder på én gang, og en læser uden slægtskab skal også kunne begynde. *Fravalgt foreløbig:* deling af et udsnit,
  rejseruter mellem en persons steder og historiske grænser.
- Godkendt ud fra to klikbare prøver med opdigtede steder; den anden efter input fra Codex. Intet er bygget, og ingen læsere har prøvet det.

## BESLUTTET: stamtræet på web er ét stort træ med to afstande, Familie og Slægt (projektejeren, 2027-01-01)

- **Familie** er nærbilledet med bedsteforældre, forældre, søskende og børn. **Slægt** er samme træ på afstand, som man trækker rundt i, zoomer i og folder ud; det begynder
  med tre led op og to ned. Ordene er appens.
- **Antal led op** vælges, fra to til seks. **Linjen kan følges op** gennem fædrene eller mødrene til den ældste kendte ane; resten er lukket.
- **Fem og seks led vises som fire grene** (2/1): farfars, farmors, morfars og mormors aner står som små træer af våben. Man åbner én ad gangen, også længere inde, og de
  andre bliver til en række øverst. Det er svaret på, at navnene ikke kan læses så langt ude. »Vis alle personer« giver hele tegningen. Telefonen begynder med grene ved tre led.
- **Samme slægtskab fra alle sider** (2/1): halvsøskende hænger på deres egne forældre, uanset hvem der er i midten, og den anden forælder vises.
- **Tilbage** (2/1) genskaber det forrige billede: udgangspunkt, valgt person, udfoldede grene, zoom og placering.
- **Uden en valgt person** (2/1) spørger siden »Hvem vil du begynde med?« med søgning, »Er de i familie?« og slægterne.
- **En person, læseren ikke har adgang til,** nævnes slet ikke (2/1), heller ikke i antal, rækkefølge (»nummer 4 af 12«) eller ægteskabsnumre.
- **»I familie?«** tegner forbindelsen i træet, viser den led for led og forklarer den på almindeligt dansk med ordene fra `packages/core/src/relationship.ts` (#444).
  Formodede led nævnes i teksten og tegnes stiplet.
- **En ane, der står flere steder,** er mærket, og alle veje til anen kan vises samtidig. En sikker vej går forud for en lige så kort, der er formodet; den usikre nævnes.
- **Ægtefæller har egne kort,** og børnene hænger på det rigtige ægteskab. I en stor søskendeflok vises de nærmeste, til resten åbnes. Generationernes navne og fødselsår
  står til venstre. Knapperne på det valgte kort har ord.
- En person vises i et panel ved siden af træet. Usikre slægtskaber og personer, der står flere steder i træet, kan ses (invariant 7).
- **Våbnene i træet står i farve.** Det er en undtagelse fra reglen om blæk ved en person (samme dag): i blæk bliver slægterne næsten ens, og så ses det ikke, hvor de mødes.
  Personer uden våben, ofte de indgiftede, har intet våben i træet.
- Hele slægten på én gang hører til i kolonnerne på slægtens side, som hedder »Aarbogen« ligesom i appen.
- *Hvorfor:* telefonen viser et lille stykke ad gangen, en stor skærm kan vise sammenhængen. Bredden sætter grænsen: 4 led op kan kun være på skærmen ved en fjerdedel størrelse.
- *Fravalgt foreløbig:* vifteform, godser i træet, »hvem levede i …« og fortællinger langs linjen. De afhænger af, hvor mange personer der har oplysningerne.
- Godkendt ud fra tre klikbare prøver med opdigtede personer (den tredje 2/1); anden og tredje efter input fra Codex. Intet er bygget, og ingen læsere har prøvet det.

## BESLUTTET: samme menupunkter i samme rækkefølge på web og i appen (projektejeren, 2027-01-01)

- **Hovedmenu:** Slægter · Stamtræ · Kort · Søg. Appen har Hjem forrest som fane; på web er det navnet til venstre. Web har Søg som felt og Min side og login til højre.
  Appens fane »Dit stamtræ« skifter navn til »Stamtræ« (ændrer P5 i mobilens navigationsdesign, 2026-12-04). »Personer« og »Slægtskab« udgår af webbens menu;
  »Personer« åbner i dag samme side som søgningen.
- **En slægts række:** Oversigt · Personer · Stamtræ · Kort · Besiddelser · Våben, og Præsensliste til sidst, hvor den findes.
- **»Er vi i familie?«** har ikke sit eget menupunkt, men tre faste pladser begge steder: øverst på forsiden og Hjem, inde i Stamtræ og på hver personside.
- *Hvorfor:* web og app har de samme læsere. Gratis adgang på web skal ikke være større end i appen; det bliver højst eksempler (se 2026-12-23 om forside og smagsprøve).
  *Fravalgt:* eget punkt til »Er vi i familie?« på web. Hvilke profiler eller dele af slægter der bliver eksempler, er ikke afgjort. Intet er bygget.

## BESLUTTET: navigationen bygger på emnet først og visningen bagefter (model 1), med Kort, Søg og slægtskab som egne indgange (projektejeren, 2027-01-01)

- **Reglen:** menuen fører til en ting, og på tingen vælger man, hvordan den vises. En slægt og en person har hver deres side, uanset hvor læseren kom fra; steder og
  genstande kan senere få det samme. En person må aldrig være afhængig af, at der kan udpeges én rigtig slægt.
- **Selvstændige indgange:** Kort og Søg åbner altid på tværs af hele Aarbogen. »Er vi i familie?« får en fremtrædende plads på web og i appen og hedder det begge steder.
- **Ingen række for hele Aarbogen:** rækken under menuen vises kun på en slægt eller en person.
- **Filtre er en tredje ting ved siden af emne og visning.** De kan altid ses og nulstilles og påvirker aldrig andre faner i det skjulte. Kort og Søg får deres eget
  slægtsfilter, også med flere slægter. Det præciserer mobilens regel om, at kun fanen Slægter har en valgt slægt (2026-12-04).
- **Stamtræet spørger, hvem man vil begynde med,** når intet er valgt. Det falder aldrig tilbage til Reventlows stamfader.
- **Skift af slægt bevarer visningen** (i dag lander man på slægtens forside).
- **Personsiden forbliver én side.** Rækken springer til afsnittene; kun Stamtræ og Kort åbner for sig, og det tomme vises ikke. **Appens Hjem beholder strømmen.**
- *Hvorfor:* læseren kan gå fra slægt til gods til person uden at vælge forfra, og et værktøj skal ikke gætte, hvad det skal vise. *Fravalgt:* model 2, hvor menuen
  fører til værktøjer med en »Viser«-boks. Vurderet af Claude og Codex ud fra samme oplæg; ingen læsere er spurgt endnu.
- **Menuens ord** er afgjort samme dag (ovenfor). Resten af [designudkastet](superpowers/specs/2026-12-29-web-og-kort-flere-slaegter-design.md) er forslag. Intet er bygget.

## BESLUTTET: et forhold kan fjernes, når redaktionen selv har oprettet det (#552, 2027-01-01)

- **Hvad:** `red_slet_familie` fjerner et forhold uden børn, som er oprettet i Redaktionen, og som intet peger på. Det kan fortrydes. Personerne røres ikke.
- **Bogens forhold kan aldrig fjernes,** heller ikke når de ser tomme ud: bogens påstande om forældre kan pege på dem (2026-08-01, familie 726). Kendetegnet er den
  hændelse, der oprettede familien. Fravalgt: kun at se efter henvisninger, for så kunne et barnløst ægteskab fra bogen slettes ved en fejl.
- **Hvorfor det kan lade sig gøre nu:** i 2026-08-01 blev `red_slet_union` droppet, fordi en ventende skrivning kunne pege på familien efter sletningen. Siden har
  `private.validate_polymorf_subjekt_findes` låst målet (`FOR KEY SHARE`), så skrivningen nu afvises. Prøvet med to samtidige forbindelser. Kun et mærke i en histories
  tekst kan stadig nå at pege på et forhold, der bliver fjernet i samme øjeblik.
- **Et våben i brug kan ikke slettes (#555).** Fortrydes oprettelsen af et våben, der siden har fået ejere, billeder eller omtaler, afvises det (`VAABEN_I_BRUG`),
  som ved steder. Vagten gælder enhver sletning af et våben. Fravalgt: et tjek i `_version_delete_row`, for importens kontrol kender den funktion på dens indhold.
- **Knappen vises ved alle forhold uden børn.** Siden ved ikke, om forholdet er bogens; dialogen siger det på forhånd, og databasen afviser.

## BESLUTTET: gæster må kalde fem nye opslag, der hver henter et udsnit af registret (#622 punkt 1b, 2026-12-31)

- **Hvorfor:** web og app henter i dag alle slægter på én gang, og det bliver langsommere for hver bog. `public_slaegt_udsnit` (én slægt), `public_ane_kreds` (to personers
  aner), `public_navneliste` (søgning) og `public_besiddelse_slaegter` (godsernes slægter) henter kun det, siden skal bruge. `public_slaegt_udsnit_grundlag` er
  slægtsudsnittets hjælper; den er åben, fordi `public_slaegt_udsnit` læser med kalderens egne rettigheder.
- **Ingen ny viden til gæster:** svarene består af rækker, gæsten i forvejen kan læse. Én ting kan udledes, som ikke stod der før: at en synlig person er knyttet til en
  slægt, også når ingen bog giver personen en plads i den.
- **To af de fem kører med ejerens rettigheder** (`public_slaegt_udsnit_grundlag`, `public_besiddelse_slaegter`), fordi tabellernes regler ellers prøves mange gange for samme person.
  Al læsning går gennem `private.udsnit_poster`, der prøver hver person én gang med `entitet_offentlig`. `db-verify.sql` (`udsnit-622`) sammenligner som gæst med tabellerne.
- **Lofter (fejlkode 22023):** 8.000 poster og 100 led for en slægt og for godsernes ejere, 600 poster og 60 led for en anekreds. Tæt på 8.000 svarer opslagene på under
  et halvt sekund på projektejerens Mac; gæster afbrydes efter 3 sekunder.
- **Lukkes sammen med tabellerne,** når web og app kommer bag betaling.
- Design: `docs/superpowers/specs/2026-12-30-flere-slaegter-hentning-622-design.md`.

## BESLUTTET: personens egen post står forrest, og leveårene tages fra den nyeste bog, der har dem (projektejeren, 2027-01-01, #860 R39-20, #423 punkt 23)

- **Retning:** Har kun den ene af to koblede personer sin egen post i sin bog, står den forrest, også når den anden er nævnt i en nyere bog. Ellers vinder den nyeste bog som før
  (reglen fra 2026-11-15). `red_samme_som` kan stadig vælge retning, når databasens grundlag er entydigt.
- **Egen post** = personen har en bogreference (`person_external_id`). En ægtefælle, der kun er nævnt i en andens post, har ingen.
- **Leveår:** Har en nyere bog end den forreste en fødsel eller død, tages årene derfra, stadig samlet fra én bog (reglen fra 2026-11-24). Et »nævnes« i den nyere bog er ikke nok.
  Følge: nævner den nyere bog kun dødsåret, vises kun det ved navnet; fødslen står fortsat på siden. En ny fødsel eller død i Redaktionen lægges på den række, årene tages fra.
- **Bogens årstal** for en, der kun er nævnt, er partnerens bog, når partnerne peger på netop én. Er den ukendt, tages årene fra den forreste som før.
- **Gælder nye koblinger.** Allerede gemte koblinger vendes ikke, men leveårsreglen gælder også dem. Ingen databaseændring.

## BESLUTTET: databasens felter kontrolleres med typer fra skemaet, og importen deles ikke nu (projektejeren, 2027-01-01, #860)

- **R39-22:** Typerne laves af `schema.sql` i en tom database og gemmes i repoet. CI bliver rød, hvis de er forældede, og typetjekket bliver rødt, hvis et brugt felt omdøbes.
  Fravalgt: Supabases eget værktøj, som enten læser den rigtige database eller kræver Docker.
- **R39-27 er lukket som forældet:** nye bøger kommer ind med en opsætningsfil gennem `tools/ny-udgave/`.
- **R39-33 er bevidst udskudt:** `run_import_chain.py` deles først, når `_Rygrad` alligevel skal ændres væsentligt, og ingen import er i gang.
- Design: `docs/superpowers/specs/2026-12-31-fire-forslag-820-860-design.md`.

## BESLUTTET: besked om fejl hos læserne går gennem Sentry i EU, men først efter POC'en (projektejeren, 2027-01-01, #820 R38-34)

- **Hvad:** Fejlskærmene på web og mobil kan sende en kort melding til `/api/fejl`, som sender den videre til Sentry, der skriver en mail. Koden er bygget og slået fra.
- **Projektejeren slår det selv til,** når projektet er ude af POC'en. Det kræver `SENTRY_DSN` og `VITE_FEJLMELDING_URL`; mangler en af dem, sendes intet.
- **Kun felter med faste værdier og steder i koden sendes,** aldrig fejlens tekst, adressen, navne, id'er eller læserens IP-adresse. Kun en konto i Sentrys EU-region virker.
- **Fravalgt:** en tabel i vores egen database (ingen mail, og en ny åben funktion for gæster) og Sentrys eget program i siden (fejlteksten kan rumme navne).
- Design og trin til at slå det til: `docs/superpowers/specs/2026-12-31-fire-forslag-820-860-design.md`, afsnit 4.

## BESLUTTET: en oplysning uden egen datotekst gemmer bogens ord og de læste grænser (`tekst_dato`, #883, 2026-12-31)

Gælder leveår (floruit), dåb og begravelse fra et tillæg. Planens valg 1 og 5 (`docs/superpowers/plans/2026-12-31-7b-l2-skriver.md`).

- **`vaerdi_tekst` er bogens ord uændret, `date_min`/`date_max` er læsningen, og `date_raw` er altid tom.** Ordene og grænserne gemmes hver for sig; den læste værdi skrives aldrig
  alene. Det fraviger designets 5.5 nr. 6. Pakken stopper, hvis arket har mærket teksten som handlende om en anden.
- **Fravalgt: formen `text`.** Redaktørens rettelse tager formen fra prædikatet, som er `date_raw` for de tre slags, og ville lægge hele bogens tekst i datofeltet, mens en
  `text`-binding stadig passede.
- **Ingen datotekst:** siden regner selv »s.m.« og »s.å.« om, og en datotekst ved siden af ville vise datoen to gange.
- **Pris:** datolæsningen (`red_ret_datolaesning`) kræver en datotekst og kan ikke rette grænserne. En forkert grænse rettes med en ny påstand i Redaktionen.
- **Nye ord arver ikke de læste grænser.** `red_edit_oplysning`: har den gamle påstand grænser, men ingen datotekst, ændres ordene, og giver kaldet ingen dato, får den nye ingen grænser, kvalifikator
  eller sikkerhed; uændrede ord (fx kun kilden rettes) beholder dem. Det gælder kun faktatyper med en `tekst_dato`-regel: et erhvervs periode er sin egen oplysning og bliver stående, når ordene rettes. Webben siger det ved datofeltet. **Kendt rest:** mobil sender hele teksten som datotekst, når den retter dåb, begravelse eller
  floruit, så dér ændres intet ved reglen.
- **Redaktørens batchvej binder ikke formen** (`EVIDENCE_PROMOTION_TEXT_DATE_WRITER`); kun tillægskernens skriver gør. Viewet over de regler, redaktøren kan rette efter, har den
  heller ikke med.
- **Bogens påstand af formen rettes ikke; redaktøren lægger en ny.** `red_ret_paastand` og `red_ret_ocr_paastand` afviser den (`PAASTAND_FAKTATYPE_UGYLDIG`), også når bindingen ikke længere gælder. Læsefejlsrettelsen afviser kun en påstand uden datotekst og med mindst én grænse; en ældre påstand med kun et sted rettes som før, og webben tilbyder ikke rettelsen, hvor den altid afvises. En rettelse af ordene ville lade de gamle grænser
  stå. Læsefejl i ældre påstande med en datotekst rettes som før, for dér skifter grænserne med. Redaktørens egne påstande er ikke berørt.
- En dekoration er en almindelig tekst.

## BESLUTTET: et slægtsnavn kan stå på en person og følge mandslinjen (projektejeren, 2026-12-31)

- **Hvad:** To nye faktatyper på en person: `slægtsnavn` går til efterkommerne i mandslinjen, `slægtsnavn_personligt` gælder kun personen. Nærmeste navn opad vinder; uden
  et gælder linjens navn. Design: `docs/superpowers/specs/2026-12-30-navn-foelger-mandslinjen-design.md`.
- **Hvorfor:** Bogen giver navne som Ahlefeldt-Laurvig til en person og hans efterkommere, ikke til en trykt linje.
- **Går ikke videre** gennem en datter, en adoption uden for slægten eller en omstridt forbindelse. Er faren uklar, gælder linjens navn.
- **Fravalgt:** egen skriver, et antal før der gemmes, og navnet i ændringsloggen (loggen viser kun, at det er registreret). Tages op, hvis det savnes.
- **Gælder kun Redaktionen på web.** Appen viser navnene, men kan ikke oprette dem.

## BESLUTTET: forældrenes vielse bliver, når et barn slettes helt (projektejeren, 2026-12-31, #883; bygget, ikke i prod)

- **Er den slettede kun barn i familien, bliver forældrenes vielse** med dato, sted og kilder. Den handler om forældrene og kommer ofte fra en anden bog. Er den slettede
  selv en af ægtefællerne, slettes vielsen som før. Det ændrer løsning A fra 2026-11-20 på det ene punkt; alt andet indhold på familien slettes stadig.
- **Intet om barnet må følge med ud.** Så længe barnet er skjult, ser gæster kun vielsens dato. Er barnet væk, kan de også se citater og fri tekst. Derfor slettes et citat, der
  nævner barnet, med sin historik, og nævner selve vielsens påstand barnet, slettes hele vielsen. Noter, forslag, relationer og vielsesfoto på vielsen slettes altid.
  »Nævner« er et fornavn, forbogstavet foran slægtsnavnet eller fødselsåret; slægtsnavnet alene er også forældrenes. Kendes intet fornavn, slettes vielsen.
- **Det gælder også ændringsloggen.** En kilde, der er rettet eller slettet før, står kun dér, og en fortrydelse kunne hente den frem. De hændelser og rettelser på vielsen,
  der nævner barnet, slettes; resten af vielsens historik bliver.
- **Det, der bliver, står altid på kontrollisten,** for søgningen finder ikke stavefejl, kælenavne eller »deres søn«.
- **Gælder kun `vielse`,** ikke skilsmisse. En familie, der kun har én forælder og ingen andre børn tilbage, slettes stadig helt, også vielsen.
- **Dialogen siger før sletningen, hvor mange udgivne importer der ikke længere kan fortrydes,** når bogens tekst dækkes. Før stod det først i svaret bagefter.

## BESLUTTET: web og app har samme grundidé: samme opbygning og samme ord, forskellig form og vægt (projektejeren, 2026-12-29)

- **Reglen:** web og app har samme opbygning og samme ord: hvilke steder der findes, hvad de hedder, deres adresser, og hvad en visning viser. De må være forskellige i
  form og vægt: forsiden, menuens form (en række øverst på web, faner i bunden af appen) og det, kun den ene kan, fx »her hvor jeg står« i appen og Redaktionen på web.
- **Prøven:** en forskel må kun blive, hvis den kommer af situationen (skærm, brug undervejs, gæst uden login). Kommer den kun af, at de to er bygget hver for sig, skal
  den væk.
- *Hvorfor:* de samme mennesker bruger begge dele; læserne følger ikke enheden (appen er for medlemmer og abonnenter, altså også forskere); og hvert problem med flere
  slægter skulle ellers løses to gange. *Fravalgt:* at holde fast i »bevidst forskellige«.
- **Afløser** præmis 1 i review 26 (2026-07-09, »De skal ikke konvergere strukturelt«) og P1 i mobilens navigationsdesign (bekræftet 2026-12-04). Fælles ordforråd og
  adresser gælder fortsat. Mobilens fem faner ændres ikke af denne beslutning.
- **Læsere uden slægtskab,** fx forskere og adelsinteresserede, skal tænkes med i revisionen af web og kort.
- **Senere afgjort:** emnet vælges før visningen (2027-01-01, øverst). Et valg af menupunkter på web blev trukket tilbage samme nat.

## BESLUTTET: nye børn og ægtefæller i et tillæg (planen `2026-12-28-tillaeg-nye-personer.md`, #883; 2026-12-28, bygget, ikke i prod)

- **Alle nye oprettes som levende og private**, også når listen viser en død. Dødsdatoen skrives som en oplysning, og en redaktør gør personen synlig. Prisen er to klik pr. død; til gengæld kan et fejllæst
  dødstegn ikke gøre en nulevende synlig.
- **Båndet til forældrene er en medlemsrække, ikke en kildebunden påstand.** Bogen vises derfor ikke som kilde på båndet. En påstand kan lægges oven på senere.
- **Adoptiv-, pleje- og stedbørn hører ikke til slægten** (projektejeren 12/12). Første udgave opretter dem ikke; de står på arkets liste til redaktøren.
- **En redaktør kan lukke fortrydelsesfristen for én navngiven import**, så næste liste kan opdatere de personer, den oprettede. Den import kan derefter aldrig fortrydes. Det sker aldrig automatisk.
  Fravalgt: at lade næste liste skrive, mens fristen er åben; så kunne den første ikke fortrydes uden at tage den næste med.

## BESLUTTET: andre skrivemåder af et navn er kildebelagte oplysninger (projektejeren, 2026-12-28)

- **En anden skrivemåde af et navn, som en bog bruger, gemmes som faktummet `navneform`** på det, navnet hører til, med bog og side. For et slægtsnavn er det den
  linje, der bærer navnet. Steder har fortsat `place_navneform`. Bogens ord ændres aldrig.
- **Slægtsnavnet sættes ikke på et navn, der allerede ender på det** i en af de kendte skrivemåder. Klammer, parenteser til sidst og »til (gods)« tæller ikke med.
- **Systemet gætter ikke:** tilnærmet lighed bruges kun til søgning og match, aldrig til at vise eller gemme et navn.
- **Ahlefeldts grene med dobbeltnavn** er besluttet 2026-12-31, se ovenfor.
- Design og fravalg: `docs/superpowers/specs/2026-12-28-navneformer-design.md`.

## BESLUTTET: »Ingen post i …« under Familie, når den valgte udgave ikke har barnet (projektejeren, 2026-12-28)

- **Familien vises fortsat samlet fra alle udgaver**, men vælger læseren en udgave, der ikke har en post om et barn, står der »Ingen post i DAA 1939« ved barnet, eller én
  gang over børneflokken, når det gælder dem alle. Ens på web og i appen (`ingenPostI` i `packages/core`).
- **I tvivl siges intet:** forælderen skal selv stå i udgavens stamtavle, og barnets udgaver skal være kendt. Nulevende og børn født i eller efter udgivelsesåret får ingen
  note, og »Kun i …« gentages ikke. Ægtefæller har sjældent egen post og får derfor ingen.
- **»Ingen post i« og ikke »Står ikke i«:** udgaven kan nævne barnet i forælderens biografi, uden at siden ved det.
- **Fravalgt:** at skjule familien uden for den valgte udgave. Så ser det ud, som om børnene ikke findes.
- Målt 28/12 på de offentlige data: 25 børn får noten, alle ved DAA 1939, og blandt dem er der ikke fundet et barn, som mangler at blive koblet til sin 1939-post.

## BESLUTTET: dødskors ved uddøde slægters navn (projektejeren, 2026-12-28)

- **Revenfeld, Walstorp og Muggele får et dødskors efter navnet** på slægtens forside og i slægtsoversigterne: menuen og registret på web, slægtslisten og Hjem i appen.
  Ikke i stamtræ eller ved personer. (Oversigterne kom til samme dag; først var det kun forsiden.)
- **Korset er tegnet selv** (`Doedskors.tsx` på web, `SlaegtsNavn.tsx` i appen), fordi skriftens † er for pyntet (projektejeren): tynd streg ved det store navn på
  forsiden, lidt kraftigere i oversigterne, hvor den tynde bliver utydelig.
- **De tre står på en liste i koden** (`erUddoed` i `packages/core`). Reglen fra 25/12 gælder stadig: `historical` betyder ikke uddød, og korset sættes aldrig ud fra status.
- **Fravalgt nu:** en oplysning i databasen med kilde. Den er rigtigere på sigt, men kræver en databaseændring for tre slægter. Tages op, når flere uddøde slægter kommer til.

## BESLUTTET: ét samlet ja til en bogs import i prod (projektejeren, 2026-12-27)

- `bogstart.py prod importer` kører de otte trin til og med `familier` efter ét ja ved terminalen, også `kandidater`, hvorefter databaseændringen `klassisk-import` ikke kan
  rulles tilbage. Det gælder fra Ahlefeldt (DAA 1929). `udgiv`, `skjul` og `fortryd` kræver hver deres eget ja.
- **Hvorfor:** projektejeren skulle ellers passe terminalen i timevis og svare ja ved hver skrivning. Det er sammenligningen med facit, der fanger fejl: antal, kode, kilder,
  databasens funktioner, dødslisten og listen over dem, der kan leve, kontrolleres uændret før hver skrivning, og en afvigelse stopper importen og kræver et nyt ja.
- **Prisen:** der er ingen naturlig pause mellem skrivningerne. Importen standses med Ctrl-C, og andres ændringer i basen imens vises kun som en bemærkning.

## BESLUTTET: Ahlefeldts 15 linjenavne må ligge i repoet (projektejeren, 2026-12-27)

- Bogfilen `references/udgaver/daa-1929-ahlefeldt.json` har bogens navne på de 15 linjer (DAA 1929), også hvor de nævner historiske personer. Importprogrammet
  binder facit til bogfilen og dens placering, så den skal ligge her, før den sidste prøve køres.
- **Undtagelsen gælder kun de 15 navne.** Ingen nulevende er nævnt i dem. Al anden bogtekst og alle personnavne fra bogen holdes stadig ude af git, PR'er og issues.

## BESLUTTET: hvad kontrolsummen over et tillægs grundlag dækker (blokken `tillaeg-status`, #883, 2026-12-26)

- **Serveren udvider selv arkets mål** med samme person i andre udgaver, ægtefællerne i de nævnte familier, personernes øvrige familier og alt, der ligger
  under dem, så det meste af det, et ark glemmer, er med alligevel. At summen aldrig er mindre end det, udgivelsen rører, gælder først, når opgave 5b's
  afslutningskontrol er bygget: den afviser en udgivelse, der har skrevet uden for målet. *Pris:* et ark skal laves om, også når det er en
  nærtstående oplysning, der er rettet.
- **Ikke med:** børn i en nævnt familie og fremmede ejere af et nævnt gods (deres rettelser vedkommer ikke arket), afledte værdier, bogens tekst,
  slægts- og linjemedlemskaber og stedernes andre navne. Heller ikke billeder og et steds koordinater (med kilde, sikkerhed og QID, som skrives i samme
  ombæring): et tillæg bruger dem ikke, og et nyt foto skal ikke stoppe en udgivelse. Prøverne `tilstand_tabeller` og `tilstand_kolonner` har grundene; den
  første bliver rød, når der kommer en ny tabel, og en ny kolonne tæller med af sig selv.
- **En nærtstående, der ikke selv er i målet,** er kun med som række i familien. En rettelse af ægtefællens, forældrenes eller børnenes eget navn eller
  `levende` ændrer ikke summen; det gør navnet på et gods, en organisation eller et sted, som personens rækker peger på, heller ikke. Nævner målet familien,
  er ægtefællerne med. Et ark, der genkender en person på en anden, skal derfor nævne den anden i målet (krav 11 til B4 i byggeplanen).
- **Forhold mellem to organisationer eller to steder** er heller ikke med. Alle faste roller har andre parter (godser, personer, våben, billeder), og ingen
  funktion eller skærm laver dem. Databasen forbyder dem ikke: en fri rolle skrevet direkte med `red_relation` ses altså ikke i summen.
- **Fravalgt:** `private.reimport_canonical_json_sha256`. Den sorterer nøgler efter basens egen sortering, og arket laves på en kopi, der kan sortere anderledes end prod.

## BESLUTTET: fri tekst på vielser følger hele familien, ligesom kilde og note (blokken `vielse-tekst`, 2026-12-26)

- **Reglen (projektejeren):** må familien ikke ses som helhed, ser gæster og medlemmer vielse og skilsmisse med dato og sted og intet andet. En påstand ses kun, når den er en ren
  dato: ingen værditekst, ingen henvisning, kalenderen er tom, `gregoriansk` eller `juliansk`, og `date_raw` er tom eller kun en dato. Stedets detalje er skjult. Databasen håndhæver det.
- **Hele påstanden skjules,** for læsereglen gælder pr. række. Vielsen vises da med sted, men uden dato.
- **»Kun en dato«** er `private.er_kun_dato(text)` med sin egen lukkede grammatik, højst 60 tegn:
  - tekst = [`gift`, `gift 1°` (ét ciffer, som bogen skriver det), `viet` eller `skilt`] + udtryk. Andre mærker (født, død, † …) kan handle om en anden og afvises.
  - udtryk = [`ca.`, `ca`, `o.`, `omkr.`, `omkring`, `før`, `efter` eller `senest`] dato eller år-måned-dag (1670-11-18) · dato–dato · `mellem` dato `og` dato · `mellem` dag `og` dag måned år ·
    år/år som 1670/71 · år-år som 1670-75.
  - dato = [`den`] dag måned år · [`den`] dag/måned år · [`den`] dag.måned.år · måned år · år, evt. med »?« eller »(?)«. Foran et månedsnavn må der stå to dage: »3.-5. juni« eller »18 (28) juli«. Dag 1-31, måned 1-12 eller bogens navne og forkortelser, år 100-2099.
  - Årene skal passe sammen: ved dato–dato og `mellem` … `og` … ligger det andet år 0-100 år efter det første, og i år/år er det andet år det næste (1670/71, 1670/1671, 1699/00). I 1670-75 er de to sidste cifre højere end årets egne.
  - **Kendt rest:** to stigende tal inden for 100 år læses som årstal, og »maj 1990« kan ikke skelnes fra et navn med et årstal.
  - Eksemplerne i `tests/fixtures/kun-dato.json` er fælles: en udgave i et andet sprog prøves mod den samme fil.
- **Uafhængig af importens ordliste** (`private.fact_create_har_sted`): den kan udvides, uden at det ændrer, hvad gæster ser.
- **EXECUTE til `anon` og `authenticated` på `private.er_kun_dato(text)`:** politikkerne på `assertion` kræver det. Funktionen læser ingen data og kan ikke kaldes med navn, for
  klientrollerne har ingen adgang til skemaet `private`.
- **`fact_stedform` får `redaktion_read`,** så redaktøren ser alle steddetaljer.
- **Formen er valgt ved måling:** to opslag i `fact`, så påstande om andet end familier afgøres samlet, og den dyre familieregel kun spørges, når teksten kræver det. Grammatikken er delt
  i to udtryk, fordi ét samlet er tre gange langsommere, og funktionen er plpgsql, så kravet om årene ikke gør de almindelige datoer langsommere.
- **Udrulningen stopper,** hvis en vielse ville miste sin dato; `--uden-dato-ok` godtager det.
- **Et stempel (`conclusion.blaastemplet_af`) er en af skrivernes faste tekster eller årbogens navn.** Udrulningen tæller afvigelser på de berørte vielser og stopper ved den første;
  `--blaastemplet-ok` godtager dem. I dag er feltet sikret ved, at alle skrivere bruger faste tekster; databasen håndhæver det ikke. `koer-blok.zsh --optael` efter hver import
  tæller også fremmede stempler og vielser, der mangler deres dato.

## BESLUTTET: udgivelsen af et tillæg venter kun på sin første lås (2026-12-26)

- **Problemet:** opgave 1 i [byggeplanen for tillægskernen](superpowers/plans/2026-12-26-tillaegskerne.md) viste, at redaktørens handlinger og importerne ikke
  alle tager databasens låse i samme rækkefølge. Venter udgivelsen på én af dem med en anden lås i hånden, kan de stå og vente på hinanden, og databasen
  afbryder den ene med en fejl (40P01). Det skete i forsøg med »flyt barn«, »vælg forældre«, biografierne, »Slet helt« og i en ring med tre parter: en import,
  »flyt barn« og udgivelsen.
- **Valget:** udgivelsen venter kun på `daa-reimport`, som er dens allerførste lås. Alle andre tager den kun, hvis de er ledige; ellers stopper den med
  `TILLAEG_LAAS_OPTAGET`, før noget er skrevet. Den, der venter, har altså ikke andet i hånden, og ingen må bede om `daa-reimport` med en anden lås i hånden
  eller tage flere af dem i en anden rækkefølge. Så kan den ikke være med i en ring, *mens den tager sine låse*, uanset hvor mange der er med.
  `tests/sql/tillaeg-laase-inventar.py` bliver rød, hvis en funktion i `schema.sql` bryder den regel; flere kald i samme transaktion ser den ikke. Afprøvet
  med to og tre forbindelser: ingen 40P01, og alle parter lykkes.
- **Forbehold:** løftet gælder, til `red_tillaeg_laas` er færdig. De senere trin kan stadig vente højst 300 ms på en glemt række, en fremmednøgle eller en unik
  nøgle, og imens kan en redaktør, der venter på udgivelsen, få fejlen og må gemme igen. Udgivelsen er da hel eller helt væk.
- **Prisen:** en sletning, en fortrydelse, en gemning eller en læsning af ændringsloggen i netop det øjeblik stopper udgivelsen. Programmet gør derfor selv
  højst tre forsøg med 5 s pause.
- **Fravalgt:** at vente på fortryd-låsen (P1a) og importrækken (P1) og kun tage resten som forsøg. Det ville standse færre udgivelser, men så skal hver ny ring
  vurderes for sig; den med tre parter blev først fundet ved en gennemgang.
- **Et tillæg udgiver ingen biografier** (`TILLAEG_BIOGRAFI`): skjules de, får publiceringsloggen nye rækker hver gang, og så kan en fortrydelse ikke
  godkendes på forhånd.
- **Fravalgt:** at rette »flyt barn« og »vælg forældre« i samme ombæring. Det er rigtigt for risikoen mod `red_fortryd_change_set` (#397 R37B-6), men ændrer redaktørens
  funktioner i prod og dækker ikke den næste.
- **`red_tillaeg_laas` tager alle låsene selv, også importens skriverlås.** Tog programmet den pr. manifest som i dag, ville den komme efter ændringsloggen.
- **`daa-reimport` tages også for grundlagets profiler.** Udgivelsen låser grundlagets importrække, og en samtidig skjulning af grundlaget og en »Slet helt« kunne
  ellers lukke en ring med den (40P01 i 2 af 2 forsøg; 0 af 3 bagefter).
- **Kendt rest:** dagens importer har stadig den omvendte orden og kan give samme fejl mod »Slet helt«, hvis de kører samtidig. Intet skrives halvt (#397 R37B-6).

## BESLUTTET: den, bogen regner til slægten uden at give ham en linje, hører til slægten, og anon får EXECUTE på én læsefunktion (2026-12-26)

> Projektejeren 26/12, efter at 10 af de 137 nye personer fra 7b ikke stod på nogen slægts sider.

- **Ændrer reglen fra 25/12** om, at slægtens navn og våben kræver en linje. Nu gælder: slægtens navn og våben står ved den, der har en linje i slægten, **og ved den, en udgave regner
  til slægten uden nummer og linje** (`person_slaegt_membership` af arten `agnatic` eller `editorial`). De og deres ægtefæller står på slægtens sider. En ægtefælle får
  fortsat ikke selv slægtens navn og våben, og adopterede og børn af kvindelinjen er ikke omfattet.
- **Linjelister, linjetal, »Navn«/»Fornavne« og fødenavne er uændrede:** de følger kun linjen. Kortene i feedet følger også fortsat linjen.
- **Slægtsnavnet i navnereglerne ændrer sig for de unummererede og deres ægtefæller** (`slaegtsnavnFor`): det er nu deres egen slægts, hvor det før var registrets første
  (Reventlow). Har en person linje i én slægt og er unummereret i en anden, styrer linjen fortsat navnet.
- **Tallet på en anden slægts sider kan falde lidt.** Har en indgift nu sin egen slægt, er hun en person fra en anden slægt: hun står ikke længere på mandens slægts personliste og
  tælles ikke med (reglen nedenfor, 25/12 med rettelsen 26/12), og familien følges ikke videre gennem hende. Hun og hendes forældre og søskende står på hendes egen slægts
  sider. Stamtræet viser hende stadig hos manden.
- **Anon-grant:** `public.public_slaegtsmedlemmer_uden_linje(bigint[])` har EXECUTE for `anon` og `authenticated`. Den giver kun `person_id` og `slaegt_id`, kun for
  personer, kalderen selv kan se (`entitet_offentlig`), og kun i udgivne slægter; redaktionen får alle. Listen af personer er valgfri: den kan kun give færre rækker, aldrig flere, og over 600
  numre afvises med `22023`, som kredsens eget loft. `SECURITY DEFINER`, fordi medlemstabellerne er lukkede for klienterne og forbliver det.
- **Hvorfor ikke en privat funktion:** `public_slaegt_personer()` og `public_person_kreds()` kører med gæstens egne rettigheder, og en gæst har ikke adgang til skemaet `private`; kaldet ville
  fejle. Fravalgt: at gøre de to kald `SECURITY DEFINER` (så skulle hele deres adgangskontrol skrives om) og at give læseadgang til medlemstabellen (den viser også arten og
  rækker om skjulte personer). Klienterne kalder ikke funktionen direkte; de læser feltet `slaegter_uden_linje` i de to kald, de allerede laver.
- **Pris:** personsidens kald spørger kun om kredsens egne personer, så det er ikke blevet dyrere og vokser ikke med registret. Målt lokalt som gæst med opdigtede personer, bedste kald før →
  efter: 10 → 9 ms ved 2.000 personer (185 uden linje) og 5 → 5 ms ved 20.000 (1.847 uden linje). Hele slægtens kald: 231 → 282 ms og 636 → 685 ms. En gæst har 3 s.
  Fravalgt: én forespørgsel med »listen er NULL eller …«; den læser hele tabellen, også når listen er kort.
- **Reservevejen side for side** (`slaegtTabeller.ts`) har ikke feltet: den bruges kun, når databasen mangler de samlede kald, og viser personerne som før.

## KRAV FØR NÆSTE ÆLDRE BOG: fire huller fra reviewet af importværktøjerne (2026-12-26)

Et uafhængigt review (Claude) af den del, slutreviewet ikke nåede, fandt ingen vej fra de lokale værktøjer til prod. Ingen af fundene rammer Ahlefeldt; alle er målt på hele bogen.

- **Rettet:** i en bog med fortløbende linjer kunne nummererede personer lige under en ny linje forsvinde uden fejl, og en slugt slægtledsoverskrift kunne give børn en forkert
  forælder. Nu stopper begge dele. Bogen giver de samme 1.380 poster som før.
- **Skal ses igennem i hver ny bog:** (1) poster uden eget fødselsår, hvor en anden er nævnt ved navn før dødskorset (»arvede Testgaard fra Per Fiktiv † 1901«). I Ahlefeldt er det
  78 poster; alle kors er personens egne, og det seneste er fra 1871. (2) Ægtefællenavne, der begynder med en stilling (»Gartner Hans Prøve«). I Ahlefeldt er der ingen blandt 809.
- **Hvorfor ikke en regel nu:** begge kræver en ny regel, der rammer mange rigtige poster. De løses, når en bog har dem.

## KENDT GRÆNSE: importen af ældre udgaver skriver ikke ægtefællens dødsår (2026-12-26)

- **Hvad:** En ægtefælle uden egen post får navn og fødselsår, men dødsåret (»† 1812«) står kun i hovedpersonens tekst. Det gælder al import ad relationsvejen, og
  årstalskontrollen i kædeprøverne låser nu opførslen, så en ændring ses.
- **Omfang i Ahlefeldt:** 524 af 827 vielser har et dødstegn i ægtefællens led (optalt med en enkel tekstregel, så tallet er omtrentligt). Læseren ser året i biografien,
  men ikke som dato på ægtefællen.
- **Retning:** Datoerne tilføjes efter importen ad den fælles tillægsvej (#883), når den findes. At lægge det i databaseudkastet nu ville kræve ny kode, nyt review og nye fulde
  prøver af den del, Bardenfleth står for at skulle bruge. Et forkert læst dødsår er desuden dyrt: det kan gøre en levende synlig.
- **Post med henvisning:** Er en stamfader også trykt som henvisning (»Efterslægt, **II,** S. 4.«), bekræftes henvisningens dødsår ikke. Stamfaderens egen post har året.

## BESLUTTET: ni ægtefæller i Ahlefeldt (DAA 1929), gift 1920-27 uden kendt fødselsår, regnes for døde (2026-12-26)

- **Beslutning (projektejeren):** Bogen nævner hverken deres fødselsår eller død. Var de 18 år ved vielsen, er de mindst 117 år i dag. De oprettes som afdøde.
- **Afgrænsning:** Gælder kun de ni på den private liste, bundet til filens sha256. Det er ikke en regel for andre bøger. Slægtens egne mulige nulevende er fortsat skjult.

## BESLUTTET: i poster, hvor alle årstal er senest 1850, er en enklere læsning nok til at bekræfte fødsel og død (2026-12-26)

**Merget 26/12 med #901.** Ligger i `livskrydstjek.py`, som ældre udgaver er fælles om. Ingen databaseændring.

- **Problemet:** Modellens fødsels- og dødsår skrives kun som oplysning, når opdelingen læser det samme år. Dens læsning er stram for at beskytte dem, der kan leve, og siger
  »ved ikke« ved ethvert ukendt ord efter årstallet. I Ahlefeldt-bogen stod 150 fødsler og 280 dødsfald derfor kun i teksten, uden at noget var forkert.
- **Reglen:** Kan alle årstal i posten læses, og er de senest 1850, er året bekræftet, når mærket står præcis én gang i personens eget afsnit før vielsen, ingen anden er nævnt
  før det, leddet har ét årstal uden tvivl eller interval, og modellens værdi står ordret om mærket. Et ord som »falden« tæller kun, når det åbner sit led, for ellers kan det
  være en navngiven andens død. Et årstal, der ikke kan læses (»12/3 98«, »19I4«), stopper reglen, for det kan være sent. Et kors, opdelingen selv tvivler på, bekræftes aldrig.
- **Review:** Et uafhængigt review (Claude) sagde nej til første udgave, fordi den kunne bekræfte »da Per Fiktiv døde 1651«. Eksemplerne er nu test. I Ahlefeldt-bogen fandt det
  ingen forkert person og intet forkert år blandt første udgaves 225 datoer.
- **Skærpet 26/12:** en ny kontrol viste, at den stramme læsning kunne bekræfte en andens år, når den enklere sagde nej. Begge veje spørger nu først det samme. Oplysningen bliver et
  kort, når et årstal ikke kan læses, når et senere årstal (også vielsens) modsiger døden, eller når en anden er nævnt ved navn før mærket. Kun når personens eget fødselsår er sikkert,
  højst 1906 og står før navnet, ses der bort fra navne tidligere i karrieren: da er personen død under alle omstændigheder. Har modellen udeladt året, bruges det sikre år ved
  korset, og findes det ikke, bliver det et kort. Prisen er ni kort mere i DAA 1948. Tilsvarende beviser en
  vielse intet om ægtefællens død, når et årstal i hovedpersonens vielser ligger efter dødsåret, eller hovedpersonen ikke var fyldt 14.
- **Virkning i Ahlefeldt (DAA 1929), målt 26/12:** 186 dødsår, 67 begravelser og 17 fødsler mere er uafklarede, og 120 poster får et dødskort, som er besvaret efter gennemsyn af bogen.
  De fleste skyldes steder, regimenter og fyrster nævnt før dødskorset. Fravalgt: en håndbekræftet liste pr. bog, som kunne redde ca. 150 datoer. Den kræver ny fælles kode og et nyt
  hash-bundet grundlag, og datoerne kan tilføjes ad tillægsvejen (#883) sammen med ægtefællernes dødsår.
- **Måling:** 206 datoer mere før skærpelsen (89 fødsler og 117 dødsfald). Nyere poster læses som før; de datoer, der mangler, sættes i Redaktionen.

## FORESLÅET: et ægteskab, hvis ægtefælle ikke kan navngives, tæller med, når bogen ikke siger, hvem der er mor (2026-12-25)

**Ikke indført.** Databaseændringen kræver projektejerens ja og ligger i blokken `klassisk-import` i `db-migrations.sql` (`private.foraelder_vielser`).

- **Fejlen:** Var en forælder gift to gange, og kunne importen kun navngive den ene ægtefælle, blev hun mor til alle børnene, også når bogen ikke siger, hvilket ægteskab de er af. Vielsen uden brugbart navn har ingen parter og blev derfor ikke talt.
- **Reglen:** Alle ikke-afviste vielser i forælderens post tælles. Er der mere end én, og siger bogen ikke hvilken, får barnet kun den kendte forælder, og moderen kan vælges i Redaktionen.
- **Måling:** I den hele Ahlefeldt-bog skifter 12 børn i to flokke fra en mor, bogen ikke angiver, til ingen mor. Ingen andre børn ændres. Den opdigtede 1929-bog har fået en post, der er rød uden rettelsen.
- **Kendte begrænsninger:** (1) Tager modellen ægtefællens eget andet ægteskab i en parentes med, tæller det også; børnene mister da moderen, men får aldrig en forkert. (2) Er en vielse slet ikke læst, og svarer redaktøren »ja, et ægteskab« på dækningskortet, får børn uden overskrift stadig den læste ægtefælle. Ahlefeldt har ingen af delene for poster med børn uden overskrift: de tre poster med et ulæst sted og ni sådanne børn er alle hustruens eget senere ægteskab. En regel, der altid fjernede moderen ved et ulæst sted, ville tage den rigtige mor fra dem.
- **Den almindelige vej i prod** (`public.red_apply_reimport_family_create` uden profilvalget `mor_af_overskrift`) har samme hul og er ikke rettet her.

## FORESLÅET: importen leder kun efter en ægtefælle at genbruge, når kilden har en tekstrevision (2026-12-25)

**Ikke indført.** Databaseændringen kræver projektejerens ja og ligger i blokken `klassisk-import` i `db-migrations.sql` (»Hastighed«).

- **Problemet:** `private.write_relation_persona` ledte ved hvert ægteskab efter en ægtefælle, der kunne genbruges efter en tekstrevision, og læste alle påstande
  igen for hver ægtefælle, der allerede var skrevet. Tiden voksede med kvadratet på antallet. I prøven med Ahlefeldts 1.380 poster tog hvert ægteskab
  10 sekunder efter 300 og ville have holdt én transaktion åben i timer.
- **Rettelsen:** opslaget køres kun, når kilden har en påstand, der er forældet af en tekstrevision. Betingelsen er et led i opslagets egen, så svaret er
  uændret. Trinnets 725 ægtefæller tager nu under 2½ minut.
- **Hvem det rammer:** alle udgaver. Den var for lille til at ses ved importen af Walstorp, Muggele og Revenfeld.
- **Dækning:** `test-relation-persona-reuse.sql` og de øvrige importtests er grønne med og uden rettelsen.

## FORESLÅET: en titel midt i ægtefællens navn tages ud, når en ældre udgave importeres (2026-12-25)

**Ikke indført.** Databaseændringen kræver projektejerens ja og ligger i blokken `klassisk-import` i `db-migrations.sql` (D10).

- **Problemet:** de ældre årbøger skriver »Else Baronesse von Prøve«. Importen opretter ingen med en titel som navn, så ægtefællen skulle oprettes i hånden, og
  børnene manglede så længe den ene forælder. Det gælder 76 af 827 vielser i Ahlefeldt og syv i Bardenfleth.
- **Reglen:** præcis ét adelstitelord midt i navnet tages ud, så personen hedder »Else von Prøve«. Er der to titler, står titlen først eller sidst, eller
  rummer navnet »til«, »og«, »af«, en fyrstetitel eller en stillingsbetegnelse, parkeres ægtefællen som hidtil. Den gælder kun kilder med den klassiske vielsesform; andre udgaver er uændrede.
- **Bogens ord bevares:** omtalen i kildelaget er stadig ordret. Navnets bevis bærer en egen regel (`relationspersona-navn-v2`) og det udeladte ord.
- **Virkningen** på hele Ahlefeldt: 71 navne bliver brugbare, set igennem enkeltvis, og 31 ægtefæller er tilbage til Redaktionen.
- **Krav for hver ny bog:** de navne, reglen ændrer, ses igennem enkeltvis før godkendelsen. Reglen kender ikke et titelord, der er et slægtsnavn (»Peter Greve Hansen«), en
  stilling foran titlen (»Hofdame Komtesse Else Prøve«) eller titler uden for listen (»Fyrstinde«, »Gräfin«, »Freifrau«, »Enkegrevinde«). Ingen af de sidste findes i Ahlefeldts vielser.
- **Ændrer** Bardenfleths kendte grænse fra samme dato (importen opretter ingen med en titel i navnet), hvis de henter ændringen ind.
- **Fravalgt:** et script, der opretter ægtefællerne gennem Redaktionens funktioner bagefter. Det ville gå uden om importens kontrol af dubletter, levende og kilde.

## BESLUTTET: en ny titel fra et tillæg skifter aldrig den øverste titel uden et ja (2026-12-26)

- Giver en præsensliste eller et andet tillæg en person en adelstitel, som siden ikke kender, kan den blive den titel, læseren ser øverst. Redaktøren får da
  et kort for hver person og svarer ja eller nej (projektejerens valg, #883). Uden et ja stopper udgivelsen.
- **Fravalgt:** at titlen skifter af sig selv. Prisen er lidt flere kort.
- Bygges i opgave 8 i [byggeplanen for tillægskernen](superpowers/plans/2026-12-26-tillaegskerne.md).

## BESLUTTET: en linjegrundlægger hører til den linje, han grundlagde (2026-12-26)

- **Projektejeren 26/12:** den, der er født i én linje og grundlægger en ny, vises i den nye, også med dens våben. *Afløser* reglen fra 2026-12-07 om, at to
  linjer med hver sit våben giver slægtens.
- **Reglen:** står personen i flere linjer i samme udgave, gælder den, hvor slægtleddet er lavest (`gaeldendeLinjeRaekker`), som i etiketten over navnet. Kan
  slægtleddene ikke skille linjerne, vises de alle, og våbnet er slægtens.
- **Kun visningen.** Begge placeringer bevares i data, under kilderne og i linjernes personlister.

## BESLUTTET: en fortrydelig personsletning afvises, når bogens spor peger på personen (2026-12-26)

- Er en person koblet til eller foreslået som match til en post i en trykt årbog, har den en publiceringshistorik eller er den oprettet af en import,
  afviser `red_slet_person` med en årsag, og forhåndsvisningen viser den før klikket (#860 R39-56). Kun »Slet helt« er mulig.
- **Fravalgt:** at rydde koblinger og forslag i den fortrydelige sletning. De er en del af dokumentationen for, hvor oplysningerne kommer fra.
- Reglen står ét sted, `private.person_slet_spaerring`. Verify-enheden `slet-spaerring` bliver rød, hvis en ny fremmednøglekolonne kan spærre uden at stå på listen.

## BESLUTTET: forældre, der ikke var gift, er en egen art familie (blokken `ugift-union`, 2026-12-26)

> Projektejeren valgte samme dag at bygge det til web og mobil. Anledningen er børn født uden for ægteskab, der selv blev adlet.

- **`family.type = 'ugift union'` betyder »uden for ægteskab«.** Alle andre værdier, også `union` fra importen og ingen værdi, vises som ægteskab, som før.
- **Medforælderen er ikke ægtefælle:** intet »Gift med«, ingen titel efter ægteskab og intet kort om ægteskab i feedet. Slægtskab, halvsøskende og slægtens sider regner med
  medforælderen som forælder.
- **Er parret også gift i en anden familie, tæller ægteskabet.** Har samme par en familie pr. udgave, skal alle derfor markeres.
- **Et ugift par uden børn vises ikke på siden.** Forbindelsen ses kun som overskrift over fælles børn.
- **`red_set_familie_type` er kun for redaktøren.** Gæster får kun id'erne på de markerede familier gennem de to læsefunktioner, de allerede har adgang til; ingen ny anon-adgang.

## BESLUTTET: importen forstår de ældre årbøgers »o. 1550« og »falden 1500« (blokken `import-dato-omkring`, 2026-12-25)

- **Problemet:** DAA 1929 skriver »o.« for omkring og ofte »falden«, »dræbt«, »druknet« eller »skudt« i stedet for »†«. Datolæseren læste dem rigtigt,
  men importens »kun dato«-regel kendte dem ikke. Personen blev oprettet uden årstal; intet blev forkert.
- **Målt på Ahlefeldt:** 144 datoer mere (92 fødsler, 52 dødsfald). Alle 144 er læst rigtigt. DAA 1948 bruger ikke »o.« og får én dato mere.
- **Reglen er stadig lukket.** Alt andet end en ren dato springes over som før, fx et sted, »var † 1470« (en grænse, ikke en dødsdato) og
  »† o. 1575, før 1578«. De ord står kun i postens tekst og kan sættes i Redaktionen.
- **Python og databasen har samme udtryk** og prøves mod samme eksempelfil. Blokken er i prod siden 2026-12-26 ([historik §120](database-historik.md)).

## BESLUTTET: L2 og L3 i 7b skrives som to tillæg til de udgivne personer (2026-12-26)

> Projektejerens svar til [designet](superpowers/specs/2026-12-26-7b-l2-l3-tillaeg-design.md) samme dag. Skrivninger og databaseændringer i prod kræver fortsat hver sit ja.

- **To importer af arten `tillaeg`** på den udgivne import, først fakta og vielser (L2), så godser og embeder (L3). De bygges efter Bardenfleths databaseændringer (#901) og på den
  fælles kerne, som #883 bygger. 7b bygger kun skriverne. *Pris:* læseren får oplysningerne senere, end hvis 7b byggede sin egen vej.
- **Bliver i biografien:** uddannelse, bopæl, civilt erhverv, rejser og navnevarianter. Militære grader og tjeneste står under »Embeder og hverv«, som hos Reventlow.
- **Kun personer, som den første import oprettede, og kun døde.** En vielse uden en familie med to kendte partnere skrives ikke. Et ukendt sted giver en oplysning uden sted på kortet.
- **Tre adlinger og fire adelsnavne skrives med Redaktionens funktioner,** ikke af importen. Afløser S7 i [designet fra 1/12](superpowers/specs/2026-12-01-7b-samlet-importvej-design.md), hvor
  adelsnavnet skrives af importen.
- **Nye godser godkendes på én liste i arket,** før de oprettes. Fravalgt: en fast side i Redaktionen for et tocifret antal.
- **Godser og embeder fra bogen kan rettes, men ikke fjernes, efter de 14 dage,** som hos Reventlow. Et embede på en forkert person eller institution kræver en særskilt rettelse.
- **Kategorier uden forslag** (bisættelse, skilsmisse, dødsårsag, klosterindgang, fødenavn) bygges først, når en bog har dem.

## BESLUTTET: rygraden i 7b udgives før L2 og L3 (2026-12-26)

- Projektejeren udgav rygraden ([historik §116](database-historik.md)) før L2 (øvrige fakta) og L3 (godser og embeder), selv om
  [spec'en](superpowers/specs/2026-12-01-7b-samlet-importvej-design.md) lægger prod efter dem.
- **Følge:** importen kan ikke længere fortrydes, og L2 og L3 skrives senere som tillæg til udgivne personer.

## BESLUTTET: anon får EXECUTE på én private-funktion mere, så vielsen kan ses trods et skjult barn (#883 B0, 2026-12-26)

- **Anon-grant:** `private.family_par_offentligt(bigint)` har EXECUTE for `anon` og `authenticated`, fordi politikkerne på `fact` kalder den. Den kan ikke kaldes med navn (ingen
  USAGE på `private`) og svarer kun ja eller nej. SECURITY DEFINER, fordi `family_member`'s egen politik skjuler netop de medlemmer, reglen skal regne med.
- Byggeplanen er godkendt af projektejeren samme dag; reglen selv står i beslutningen om vielsen og kilden.

## BESLUTTET: læsereglen for fakta følger konklusionens status, og anon får EXECUTE på én private-funktion (2026-12-25)

- Et faktum, hvis konklusion er `tilbagetrukket`, læses kun af redaktøren. Påstande, konklusion, kilder og noter arver reglen. Projektejeren har godkendt målet.
- **Anon-grant:** `private.fakta_tilbagetrukne()` har EXECUTE for `anon` og `authenticated`, fordi politikkerne på `fact` kalder den, og et politikudtryk udføres med kalderens rettigheder.
  Funktionen står i `private`, som klientrollerne ikke har USAGE på, så den kan hverken kaldes med navn eller gennem PostgREST. Den giver kun id'er. SECURITY DEFINER, fordi `conclusion`'s egen politik spørger `fact`.

## BESLUTTET: færdigbyggede sider venter på betalingen, og søgning og stamtræ gøres klar til flere slægter senere (#622, 2026-12-25)

> Projektejeren 25/12. #622 bliver stående åbent med det, der venter.

- **Betaling kommer ikke foreløbig,** men kan blive aktuel senere. Afgørelsen om forside og smagsprøve (2026-12-23) står ved magt til den tid.
- **Færdigbyggede sider for afdøde og jobbet til forsidens fil er udskudt**, til betalingen tages op. *Hvorfor:* siderne ville ligge åbent og skulle
  laves om, hvis de kommer bag betaling, og personsiden viser allerede navnet efter ca. 2 s på en telefon med langsomt net. *Pris:* de første
  besøgende efter en udgivelse kan vente ca. 11 s på forsidens blade. Betalt Supabase er også udskudt.
- **Søgning, stamtræ og »Er vi i familie?« henter fortsat hele slægten** (punkt 1b). Målt lokalt med opdigtede personer: klar efter ca. 3,3 s ved
  2.000 personer og ca. 10-11 s ved 20.000. Med dagens ca. 1.800 personer haster det ikke, men det skal løses, før basen vokser væsentligt.
  Mål igen efter hver større import. Personsiden er ikke berørt: den henter det samme ved 2.000 og 20.000 personer.

## BESLUTTET: tre valg til redaktionens Overblik (#552, 2026-12-25)

> Projektejerens svar til [designet af etape 3](superpowers/specs/2026-12-25-redaktion-etape3-overblik-design.md). Designet som helhed er godkendt samme dag.

- **»Seneste ændringer« viser kun det, nogen har gemt med en knap** på hjemmesiden eller i appen (`change_set.handling_noegle`). Fravalgt: også importer og store
  rettelser fra Mac'en, fordi én af dem kan skubbe alt andet ud af listen. De står fortsat i historikken på den enkelte post.
- **Datoer, som udgaverne er uenige om, kommer først på Overblik i etape 6,** hvor de også kan afgøres.
- **Rækkefølgen 3, 4, 5, 6 fastholdes.** Fravalgt: etape 6 lige efter 3.
- **[Planen](superpowers/plans/2026-12-25-redaktion-etape3-overblik.md) er godkendt samme dag,** med to nye læsefunktioner kun for redaktører: `red_seneste_aendringer` og `red_sted_navneformer_alle`. Den sidste
  er tilføjet, fordi steder ellers kun kan søges på hovednavnet. Ingen anon-adgang. Hver merge og databaseændringen kræver fortsat særskilt ja.
- **»Seneste ændringer« må tage op til 2 sekunder ved det første kald** i en ny forbindelse og højst 700 ms ved de næste. Første kald blev målt til 1.473 ms i prod. Fravalgt: at holde fast i 700 ms
  for alle kald, fordi årsagen så først skulle findes med flere målinger i prod. **Hævet til 3 sekunder af projektejeren 26/12:** målt til 2,0 og 2,3 sekunder i nye
  forbindelser ([§119](database-historik.md)). Kun redaktøren mærker det, og kun ved det første kald. De 700 ms for de næste gælder stadig. Overblik kan bygges.

## BESLUTTET: hvilke slægter siden viser, afgøres af `slaegt.status` i databasen (7b L4, 2026-12-25)

> Projektejeren: »Slægterne ser ud til at blive oprettet som linjer under slægten reventlow i stedet for egne slægter.«

- **Synlig for alle:** status `active` eller `historical`. **Kun for redaktører, mærket »Ikke udgivet«:** `inactive`. Enhver anden status vises for ingen.
  Bardenfleth og Ahlefeldt kræver derfor ikke ny kode for at få egne sider. `historical` betyder ikke, at slægten er uddød, og siden siger det aldrig. (Ændret 28/12: tre navngivne slægter får et dødskors, men ikke ud fra status.)
- **Reventlow står stadig i koden**, så siden kan tegnes, før listen er hentet. En tom liste eller en liste uden Reventlow er en fejl: så vises kun Reventlow, med »Prøv igen«.
- **En anden slægt nævnes aldrig, før listen har bekræftet, at læseren må se den**, heller ikke på en personside. Databasens svar om en person kan rumme en skjult slægts linje.
- **Hvem hører til en slægts sider:** personer med en linje i slægten og deres nærmeste familie. En ægtefælle uden linje står under familiens slægt; er der flere, vises stamtræet uden
  slægt. Slægtens navn og våben står kun ved dem, der selv har en linje i den
  (ændret 26/12: også ved dem, en udgave regner til slægten uden linje).
- **En person fra en anden slægt står ikke på slægtens personliste** (projektejeren 26/12, om en Reventlow, der er far til den første Revenfeld). Han tælles heller ikke med
  og har ikke steder på slægtens kort eller kort i dens feed, men stamtræet viser ham stadig som forælder eller ægtefælle. En ægtefælle uden egen slægt er med som før.
- **En besiddelse står kun under ejerens egen slægt** (projektejeren 26/12). En far fra Reventlow vises på sit barns slægts sider, men hans godser gør ikke. En ejer uden
  slægt, fx en ægtefælle, følger familien. Fravalgt: at godserne følger alle, der vises på slægtens sider.
- **En linje, der kun er slægten selv** (slægtens eneste linje med kode, og den hedder som slægten), vises ikke som linje. Reglen er generel; der står ingen koder eller id'er i programmet.
- **Ingen databaseændring.** Design, kendte rester og rækkefølgen kode → gennemsyn → udgivelse: [designet](superpowers/specs/2026-12-25-flere-slaegter-visning-design.md).

## BESLUTTET: præsenslister læses af én Claude-læser og kontrolleres mod PDF'ens tekstlag (2026-12-25)

> Projektejeren spurgte, hvorfor siderne blev læst to gange, og sagde ja til at skifte, hvis metoden bestod en prøve.

- **Afløser** kravet om to læsere for præsenslister og dødslister. Stamtavler er ikke omfattet: de er ikke prøvet, og deres tekstlag er dårligere belyst.
- **Hvorfor:** i 1.217 linjer (Reventlow og Bardenfleth) førte den anden læsning ikke til én rettelse af bogstaver eller tal i Opus' læsning.
- **Prøven** på de samme sider: `presens_tekstlag.py` udpeger 17 % af linjerne. Af kunstige fejl fanger den 7.160 af 7.161 ændrede cifre, 99,2 % af
  ændrede bogstaver, 96,3 % af tabte ord, alle 166 tabte dødskors og alle 64 oversprungne linjer. Den fanger også begge de bogstavfejl, Sonnet lavede.
- **Det ser den ikke:** skilletegn, kursiv og en linje, der mangler yderst i afsnittet. Parseren stopper, når kursiv og dødsdato ikke passer sammen.
  Læser både Claude og tekstlaget forkert på samme måde, opdages det heller ikke.
- **Første brug** (dødslisterne, 69 sider, 2.684 linjer): 200 linjer blev set efter på scanningen, og læsningen holdt i dem alle. 1.764 poster er 1.699
  personer. Alle 15, der også står i Reventlows eller Bardenfleths præsenslister, har samme dødsdato begge steder.
- **Sider, der mangler i PDF'erne:** 2006-08 trykt s. 470-471 (dødslisten, L til O) og 2009-11 trykt s. 402-403 (præsenslisten, Skeel til Sperling).
- **Uændret:** det uafhængige syn på familiebåndene (trin 3 i `/daa-presens`).

## BESLUTTET: alle præsenslister og dødslister i de seks årbøger 1997-99 til 2012-14 er frigivet til Claude (#630, 2026-12-25)

- **Afløser** kravet nedenfor om at tilføje hver slægt for sig. Projektejeren godkendte først Bardenfleths 13 sider og derefter alle slægter på én gang.
- **PDF-sider:** 1997-99 (36-498), 2000-02 (32-342), 2003-05 (40-406), 2006-08 (48-454), 2009-11 (44-457) og 2012-14 (51-481). Det er hele afsnittet
  »Fortegnelse over slægternes nulevende medlemmer«, fra første slægt til siden før Vallø Stift. Grænserne er fundet med et script på overskrifterne.
- **Dødslisterne** er godkendt samme dag: 1997-99 (502-515), 2000-02 (345-354), 2003-05 (409-422), 2006-08 (458-470), 2009-11 (461-469) og 2012-14
  (485-493). De viser, hvem der er død siden sidste årbog. Der findes endnu ingen parser til dem.
- **Ikke med:** Vallø Stift, foreningens medlemsliste, stamtavlerne i samme bøger og andre årbøger. De kræver en ny beslutning.
- **Rammerne** er ellers dem i beslutningen nedenfor. Ingen import, og roadmappets rækkefølge er uændret.

## BESLUTTET: Claude må læse præsenslister for alle slægter, mens projektet er privat (#630, 2026-12-25)

> Projektejeren udvikler indtil videre alene og til eget privat brug og vil ikke vente på en afklaring af #630 punkt 1.

- **Afløser** »Andre slægter venter« i beslutningen 2026-12-24 (#883). Resten af den gælder stadig: kun Claude må få teksten, bopæl gøres ikke klar til
  import, og intet fra listerne må i repo, issues eller PR'er.
- **Synligheden er uændret:** nulevende ses kun af redaktionen. Det er forudsætningen for beslutningen, for hjemmesiden ligger offentligt på nettet.
- **Hver ny slægt tilføjes stadig bevidst:** siderne skal på allowlisten `MODEL_TILLADTE_SIDER` i `ocr_forbered.py`, med en post her.
- **Træning og lagring er afklaret:** projektejeren har slået træning på sine data fra (oplyst 25/12). Så gemmer Anthropic som udgangspunkt data i 30 dage
  ([data-usage](https://code.claude.com/docs/en/data-usage)). Undtaget er feedback, man selv sender, og samtaler, der markeres til sikkerhedsgennemgang.
- **Bøger og udtræk deles med skyen** gennem det private GitHub-repo `danmarks-adels-aarbog-kilder`, så udtræk ikke afhænger af Mac'en. GitHub opbevarer dermed
  teksten, men ingen anden AI-tjeneste må få den. Repoet må aldrig gøres offentligt, og en fuld sletning af en person omfatter også dets git-historik.
- **Ikke afklaret:** databehandleraftale, region og retsgrundlag. De tages op med juridisk rådgivning, **før** ét af disse sker:
  andre end projektejeren får adgang til oplysninger om nulevende; der åbnes for tilmelding, eller appen udgives; nogen beder om at blive slettet eller
  skjult; eller projektet bliver en del af adelsforeningens arbejde.

## BESLUTTET: bogens tekst fra en præsensliste skal kunne slettes, og det bygges før den første import (#883, 2026-12-25)

> Projektejeren valgte B i [designets](superpowers/specs/2026-12-24-praesenslister-kendte-personer-design.md) afsnit 6.

- **Ændrer** beslutningen 2026-11-14 for præsenslister: slettes en person helt, skal bogens tekst om personen også forsvinde. For stamtavler er den uændret.
- **Hvorfor:** en præsensliste handler næsten kun om nulevende. Bliver teksten liggende, kan en redaktør stadig læse navn, datoer og familie efter sletningen.
- **Fravalgt:** at lade teksten stå (A), og først at bygge sletningen, når nogen beder om det (C).
- **Følge:** opgave B1 i [planen](superpowers/plans/2026-12-25-praesenslister-tillaeg.md) skal være i prod, før en liste importeres. Selve databaseændringen kræver sit eget ja.
- **Hvordan (i prod siden 2026-12-26, [§124](database-historik.md)):** teksten dækkes med `█`, og rækkerne bliver. Det er en undtagelse fra, at kilderækker aldrig ændres: databasen tillader kun dækning, kun i en mærket bog og kun under en sletning.
- **Grænse:** står personen også i en stamtavle, bliver den tekst stående. Stamtavlen 2018-20 har egne poster om 46 nulevende. Om reglen også skal gælde dem, er ikke afgjort
  ([designet](superpowers/specs/2026-12-25-sletning-af-bogtekst-design.md) afsnit 9).
- **Rettigheder:** `anon` får intet nyt. `authenticated` får EXECUTE på tre nye funktioner, som alle afviser andre end redaktionen: `red_slet_kildetekst_preview`,
  `red_slet_kildetekst` og `red_slet_kildetekst_uddrag`. Mærket på en kilde sættes kun af ejeren i en ceremoni; ingen funktion kan gøre det.
- **Udrulningen kan rulles tilbage, til den første kilde mærkes.** Derefter nægter tilbagerulningen, for de gamle regler kan ikke læse en dækket række
  ([runbook](runbooks/bogtekst-sletning-prod.md)).

## BESLUTTET: tre importer færdige, fast godkendelsesprøve og genkendelse på tværs af slægter, før en ny stamtavle begynder (2026-12-25)

> Projektejeren spurgte, om modellen er stærk nok til at tage flere slægter selvstændigt, og bad om at få anbefalingen skrevet ind her og i roadmappet.

- **Vurderingen:** næsten, men ikke endnu. Læsning, opdeling og udtræk kan køre stort set selvstændigt. Importen kan ikke: hver ny årbog har krævet nye
  regler, og ingen stamtavle er kommet hele vejen gennem den nye kæde i prod.
- **Rækkefølgen** står i [roadmappet](evidensbaseret-genimport/roadmap.md) (»Før en ny stamtavle begynder«): de tre igangværende importer, godkendelsesprøven,
  genkendelsen på tværs af slægter og så én slægt mere fra DAA 1929 eller 1948 som gentagelsesprøve.
- **Hvorfor en fast prøve:** de farligste fejl er stille. I lokale prøver af DAA 1929 gav navnereglen 23 ægtefæller et halvt navn, og dækningskontrollen godkendte
  en kørsel, hvor alle ægtefæller manglede på grund af en fejl i et hjælpeprogram. Kun et facit lavet i hånden viste det. Begge er fundet før import.
- **Hvorfor genkendelse på tværs:** slægterne giftede sig ind i hinanden. Problemet vokser med hver slægt og afgør, om »er vi i familie?« svarer rigtigt. Det er
  ikke målt endnu, hvor mange der bliver oprettet to gange.
- **Andre kendte flaskehalse:** nye skrivemåder kan kræve en databaseændring; 102 af Ahlefeldts 827 vielser mangler et navn, importen kan bruge (76 på grund af en
  titel i navnet), og med forslaget om titler midt i navnet (samme dato) er der 31 tilbage, som oprettes i Redaktionen; ændringer i prod sker én ad gangen; nyere årbøger har flere nulevende.
- **Fravalgt:** at begynde på flere slægter nu og rette modellen undervejs. Så skal samme fejl findes og rettes i flere bøger på én gang.
- **Uændret:** 7b er det aktive mål, og tillægget til præsenslisterne (#883) er næste mål efter 7b's første import.

## BESLUTTET: Claude må udfylde håndarket for de seks i DAA 1948, der kan leve i dag (2026-12-25)

- Projektejeren 25/12: »Du må gerne selv udfylde arket eller finde de svar du skal bruge«. Det ændrer 22/12's regel om, at de seks indtastes i hånden, og gælder kun dette ark.
- De seks er stadig ikke med i faktaudtrækket, og positivlisten er uændret. Der er kun taget navn, fødsel og vielse med; stillinger er udeladt (invariant 8). Teksten er offentligt udgivet i 1948.
- De oprettes fortsat som levende og er skjult for læsere. Svarfilen ligger kun lokalt.

## BESLUTTET: ét program til prøveimport af en ældre udgave, kun mod en lokal kopi (2026-12-25)

- `tools/ny-udgave/proeveimport.py` kører hele importen af en bog i den form, `references/udgaver/<bog>.json` beskriver. Programmet er navngivet efter opgaven, ikke efter bogen, og
  erstatter den rækkefølge, der før kun stod i kædeprøven.
- Det bygger på 7b's `importstart.py` og kan ikke pege på prod. Fravalgt: at udvide `importstart.py`, som er bundet til 7b's profiler og er i brug i prod.
- Programmet lægger selv databaseudkastet i kopien, men kun når hver funktion, det ændrer, er præcis den, udkastet er skrevet til. Indførelse i prod er en særskilt beslutning.
- Det kalder aldrig en model: gemte svar bindes til kildens nye id, og mangler ét, stopper kørslen.

## BESLUTTET: en præsensliste både opdaterer kendte personer og opretter nye; næste mål efter 7b's første import (#883, 2026-12-25)

> Projektejeren 25/12: »ja, tillægget skal være næste mål«, og idealet er »en kombination af tillæg og import, sådan at allerede eksisterende personer bliver opdateret
> med nye data for hver ny præsensliste, og at nytilkomne børn og ægtefæller oprettes«.

- **Én liste, ét ark, én import.** Fravalgt: to importer pr. liste, først opdatering og så oprettelse. Det giver to ark og to fortrydelser for den samme side i bogen.
- **Rækkefølge:** 7b's første import er stadig det aktive mål. Tillægget bygges oven på Bardenfleths databaseændringer, fordi begge rører de samme funktioner.
- **Bekræftelser gemmes** (projektejeren 25/12): gentager listen noget, databasen har, skrives det som endnu en påstand med kildehenvisning på det
  samme faktum, så man kan se, hvor mange bøger der er enige. Konklusionen ændres ikke.
- **Et nyt barn skjuler ikke forældrenes vielse** (projektejeren 25/12: »Nej, behold den synlig«): er begge ægtefæller offentlige, ser gæster vielse og
  skilsmisse, også når et barn lever. I dag skjuler ét ikke-offentligt medlem dem (`family_offentlig`). Barnet, familiens billeder og kilder er fortsat
  skjult, og en levende ægtefælle skjuler stadig vielsen. Fravalgt: at beholde reglen og kun vise de ramte familier på arket. Reglen kommer til at gælde
  alle familier og skal være i prod, før en liste opretter nye personer; lister med kun kendte personer venter ikke på den. Opgave B0 i
  [planen](superpowers/plans/2026-12-25-praesenslister-tillaeg.md); hænger sammen med #909. Intet er bygget.
  **Kilden til vielsen** er også skjult, når et barn er skjult (projektejeren 26/12: »Ja, skjul kilden«): citatet kan nævne barnet. Det samme gælder noter
  ved vielsen; dato og sted ses. [Design](superpowers/specs/2026-12-25-synlighed-vielse-og-ti-aar-design.md).
- **En død person er skjult for gæster i ti år efter dødsfaldet** (#909, projektejeren 26/12: »Godkend reglen«). Er dødsåret ukendt, er personen skjult,
  til der er gået 110 år fra fødslen. Er begge år ukendte, ses personen som i dag. Talt i prod 26/12: 4 af 914 synlige personer skjules, og ingen børn
  mister en synlig forælder. Regnes ud ved hvert opslag; en gemt dato er fravalgt. Bygges efter vielsesreglen, og ikke mens en import er i gang. Samme design. I prod 2026-12-31 (§135).
- **Bogens tekst** er afgjort samme dag, se afsnittet om sletning ovenfor. Hver databaseændring og hver import kræver sit eget ja.

## BESLUTTET: forsidens fil bærer kun det, bladene kan vise, og startfilen sender sidens første kald (#622 trin 6, 2026-12-24)

- **Filens indhold (version 3).** De bladtyper, der er slået til, er portrætter, »på denne dag« og samlede blade. Teksten til en biografi klippes derfor
  til det, bladet viser, og datoer og hændelser begrænses til måneder omkring dagen (`web/src/data/forside/slank.ts`). Tændes en anden bladtype, slår
  slankningen selv fra, og filen er hel igen. Et fastgjort blad vises, selv om typen er slukket: redaktionens skærm kan fastgøre portrætter og
  historier, og begge virker som før. Andre slags kan kun fastgøres uden om skærmen og understøttes ikke af filen. Kortene vælges stadig i browseren; udvælgelse på serveren er fortsat fravalgt.
- **Tidlige kald (`web/src/data/tidligeKald.ts`).** Appens spørgsmål er uændrede. Klienten bruger startfilens svar, når både adresse og login er præcis
  det samme, højst én gang og højst 30 s gammelt. Databasens fejl gives videre, så en presset database ikke spørges ekstra. Ingen nye flader.
  Slægtssidens indledning spørges dermed fra to filer, men `public.ts` er stadig læseren af `narrative`; en test låser de to til samme forespørgsel.
  Listen over direkte narrativ-læsere er derfor uændret.
- **Rækkefølgen er målt.** Sendes slægtens kald samtidig med appens fil, vises toppen 1 s senere på et langsomt net. De venter derfor på filen. Kun
  slægtssidens indledning (få kB) sendes med det samme.
- **Fravalgt efter måling:** at vente med at forhåndshente de andre siders filer (ingen forskel), og at give forsidens fil længere tid, når svaret er
  begyndt (ingen forskel, når filen er slank).
- **Målet på 2,5 s nås ikke på forsiden.** Et blad kræver appen, stilark og skrifter (ca. 300 kB), slægten (ca. 85 kB) og filen (141 kB). Alene de
  tager ca. 2,6 s på 1,6 Mbit/s, før ventetid og regnetid er talt med. Overskriften står efter 1,8 s.

## BESLUTTET: Claude må læse og udtrække de trykte præsenslister; Reventlow først (#883, #630, 2026-12-24)

> Projektejeren 24/12: »Ja, claude må læse og udtrække de trykte præsenslister.« Afløser E2's spærring af rekonstruktionen (2026-11-20) for den
> trykte tekst og afgør #423 punkt 2.

- **Hvorfor:** listerne er trykt og ligger offentligt på nettet. De kan give nye oplysninger og kontrollere dem, vi har, for slægter, hvis stamtavle er gammel.
- **Kun Claude**, også som subagenter. Teksten må ikke sendes til andre leverandører, heller ikke i reviews.
- **Omfang nu:** Reventlow i DAA 1997-99 (PDF 374-378), 2000-02 (258-261), 2003-05 (310-313), 2006-08 (343-346), 2009-11 (341-345) og 2012-14
  (358-362). Projektejeren valgte 2006-08 og 2012-14 »og flere udgaver«; de fire andre er de nyere lister, der ligger lokalt. De yderste sider rummer også
  lidt af naboslægterne; det udtrækkes ikke.
- **Andre slægter venter**, til databehandleraftale, region og lagring/træning er afklaret (#630 punkt 1). At bogen er offentlig, besvarer ikke de spørgsmål.
- **Synligheden er uændret:** `person.levende` og RLS afgør stadig, hvem der ser nulevende. Tilladelsen gælder bogens tekst, ikke nulevendes rækker i prod.
- **Børn med, bopæl ikke:** børn gøres klar til import, fordi stamtræet ellers mangler et led. Bopæl bliver kun i det lokale udtræk; den forældes hurtigt og
  er mest følsom.
- **Håndhævelse:** `MODEL_TILLADTE_SIDER` i `ocr_forbered.py` (sha256 + sideinterval, fail-closed). Spærringen af de gamle mapper `work_presens*/` i
  `.claude/settings.json` er bevidst uændret; nye udtræk ligger i den gitignorerede `work_praesensliste_reventlow/`.
- **Ikke ændret:** eligibility-politikkerne i `evidence_runner.py` og `export_model_eligibility_policy.R`. De styrer modelkørsler på poster i databasen, og
  præsenslisterne er ikke registreret dér. En politik for dem hører til, når kæden skal køre på en præsensliste.
- **Rammer:** ingen DDL eller import. Roadmappets aktive mål (7b) er uændret. Repoet er offentligt: ingen navne eller datoer fra listerne i repo, issues eller PR'er.

## BESLUTTET: Ahlefeldt (DAA 1929) klargøres til import efter 7b og Bardenfleth (2026-12-24)

> Projektejeren vil have Ahlefeldt bragt så langt mod import, som det er fagligt muligt. Intet af det er i prod.

- **Planlagt rækkefølge:** 7b's første import, så Bardenfleths databaseudkast, så Ahlefeldt. Ahlefeldt genbruger begges vej og bygger kun nyt, hvor 1929
  er anderledes.
- **Flere sider må læses:** PDF-side 879-892 (»Henvisninger« og »Tilføjelser og Rettelser«) i samme fil, kun for det, der handler om Ahlefeldt. Samme
  regler som for 499-722: kun Claude, ingen bogtekst i repoet. `MODEL_TILLADTE_SIDER` spærrer for andre sider; at kun Ahlefeldt læses på siderne, er
  en arbejdsregel.
- **Listerne gennemgås af Claude selv,** som ved Bardenfleth, med bogens tekst som grundlag. Hver afgørelse gemmes med sin grund, så den kan rettes.
- **Forhåndsgodkendt, kun for Ahlefeldt i DAA 1929:**
  - Merge af egne PR'er, der hverken ændrer databasen eller appen, når tests er grønne, og et uafhængigt review ikke har alvorlige fund.
  - En backup og en lokal prøvekopi af prod, når 7b's og Bardenfleths databaseændringer er på plads. Kopien rummer nulevende; deres data læses ikke.
    Egne kopier slettes bagefter, backupfilen gør ikke.
  - Et nyt udtræk med Claude, hvis det nuværende ikke kan omsættes til importens form.
- **Kræver stadig særskilt ja:** enhver ændring i prod, herunder DDL, profil og kilderække, og selve importen.

## BESLUTTET: personsiden viser redaktionens oplysninger under bogens ord (#552 etape 2c, 2026-12-24)

> Udmønter beslutningen fra 23/12 (»ét samlet interface«). Design: [afsnit 6.1](superpowers/specs/2026-12-23-redaktion-samlet-interface-design.md).
> Kun web og mobil; databasen er ikke ændret.

- **Reglen:** redaktionens valgte oplysning står under bogens ord med mærket »Redaktionens oplysning«, uanset hvilken udgave læseren har valgt. Bogens ord står øverst og ændres ikke. Har ingen bog en værdi, er oplysningen selve linjen.
- **Ændrer 2026-11-12** (6e, afgørelse 9), hvor redaktionens valg kun sås i navnet øverst og uden markering. Det gælder nu kun navn, fødenavn og tilnavn.
- **Kun registrerede kilder vises** (projektejeren valgte om 2026-12-25): læserne ser altid, at oplysningen er redaktionens, men kun kilden, når den er
  valgt på kildelisten. Det, redaktøren skriver i noten, vises ikke på siden; det kan stadig læses i Redaktionen.
  Grunden er, at noterne er redaktionens arbejdsnoter. Først var det besluttet at vise dem som »Kilde: …«. Reglen gælder også »Forældre ukendt« i stamtræet.
- **Ændrer 2026-12-01** (#389): »jf. …« med ⓘ gælder kun DAA-udgaver. En anden registreret kilde vises som »Kilde: …«.
- **Vides det ikke, hvem der har skrevet oplysningen, sættes intet mærke**, heller ikke når opslaget af det fejler.
- Reglen står kun i `@daa/core` (`redaktionensOplysning.ts` og `editionFacts.ts`).

## BESLUTTET: redaktørens egne oplysninger kan erstattes, og embeder kan rettes, uden at bogens påstande røres (#552 etape 2b, 2026-12-24)

> Udmønter reglerne fra 22/12 (»redaktionen bygges om efter arbejdet«). Design: [redaktionen efter arbejdet](superpowers/specs/2026-12-22-redaktion-arbejdsgange-design.md).
> I prod siden 24/12, se §114 i [databasens historik](database-historik.md).

- **Egen oplysning:** `red_edit_oplysning` med `p_erstat_egen` sletter redaktørens egen valgte påstand og lægger den nye i ét ændringssæt, som kan
  fortrydes. Er den gamle mærket som en bogs egne ord (`citation.kvalitet = 'primær'`), bliver den stående, og formularen siger det på forhånd.
- **Embede:** `red_ret_embede` lægger en ny påstand med kopi af kildehenvisningen og flytter konklusionen. Den gamle påstand bliver stående, så
  redaktøren kan se »Før rettelsen stod der: …« ved »Ret«. Organisationen vises ikke dér: den står på relationen og ikke i påstanden.
- Bogens påstande røres aldrig ad de to veje (invariant 1).

## BESLUTTET: Ahlefeldt-stamtavlen i DAA 1929 må læses af Claude og undersøges som mulig kommende slægt (2026-12-24)

> En forundersøgelse efter samme metode som Bardenfleth (2026-12-02 og 2026-12-22). Ingen import og ingen databaseændring.

- **Læsning (projektejerens ja 24/12):** sidebilleder og tekstlag for PDF-side 499-722 i `Årbøger/DAA 1929.pdf` må læses af Claude: plancherne
  (499-525) og stamtavlen (526-722). PDF'en skal have sha256 `6184973b082e1620594833ed248eebf38cc75e61738cc8031d2e3380ed6248f7`.
  Andre sider i 1929 og andre udgaver kræver hver deres beslutning.
- **Undtagelse fra invariant 8,** med samme begrundelse som for 1948: en trykt, offentliggjort udgave, og kun dette sideinterval. Læserne er
  Claude; teksten må ikke sendes til andre leverandører, heller ikke i reviews.
- **Trinvis:** først omfang og en prøve på ca. 5 sider. Resten læses først efter projektejerens ja til skønnet. Jaet kom 24/12, og hele intervallet er
  læst ([resultat](evidensbaseret-genimport/ahlefeldt-forundersoegelse/README.md)).
- **Opdelingen er en valgfri form i det fælles værktøj** (`segment_flok.py --form fortloebende`), opkaldt efter opsætningen og ikke efter udgaven.
  Standardformen er uændret. Kun facit- og rettelsesfilen er udgavebundne, som for 1948.
- **Alle personer i intervallet udtrækkes, også dem uden kendt død** (projektejeren 24/12: bogen er en publiceret kilde og offentligt tilgængelig, og ingen
  skal springes over, fordi de teoretisk kan være i live). Det erstatter samme dags regel om, at de ikke gik gennem faktaudtræk. Gælder kun PDF
  499-722 i DAA 1929 og kun Claude. Om en person er levende eller privat ved en senere import, er ikke afgjort her.
- **Håndhævelse:** `MODEL_TILLADTE_SIDER` i `ocr_forbered.py` (sha256 + sideinterval, fail-closed).
- **Rammer:** ingen DDL, profilregistrering eller import. Roadmapets aktive mål (7b) er uændret, og Bardenfleth er stadig næste slægt.
- **Repoet er offentligt:** bogtekst og navne fra stamtavlen ligger kun i den gitignorerede `work_1929_ahlefeldt/`. I repoet står kode, opdigtede
  testdata, antal og kontrolsummer.

## BESLUTTET: ældre udgaver går gennem importvejen med regler valgt i profilen (Bardenfleth, DAA 1948, 2026-12-24)

Projektejeren har godkendt [specen](superpowers/specs/2026-12-24-ny-udgave-bardenfleth-design.md). Intet af det er i prod.

1. **Samme importvej som 7b.** Flok-nøgler, flok-henvisning, klassisk vielsesform og navneregel, dødsregel version 2 og svaret »kan leve« vælges i profilen.
   Uden valget gælder reglerne for 2018-20 og 1939 uændret.
2. **Personer, der kan leve i dag,** oprettes som levende og private, og deres tekst når aldrig en model. Projektejeren taster deres oplysninger ind.
3. **Samme person i to poster eller udgaver** forbindes med `samme_som`, skrevet af importen selv, så begge tekster bevares, og importen kan fortrydes.
4. **Modeludtræk kræver en positivliste:** posten skal stå på den med uændret tekst, og kilden skal være åben for leverandøren. DAA 1948 er kun åben for Claude.

## BESLUTTET: CI kører på main efter hver merge (#860 R39-34, 2026-12-23)

- **Hvorfor:** 79 af 240 merges kom på en main, der havde ændret sig efter PR'ens sidste kørsel. #863 og #866 var grønne hver for sig, men bragte
  tilsammen startpakken over loftet, og det blev først set lokalt i en tredje PR.
- **Altid alle jobs**, uden filteret for rene app-ændringer. En kørsel på main afbrydes ikke af den næste merge; kun den nyeste venter.
- **Ikke længere `[skip ci]` i commits:** mærket følger med PR'en ind på main og kan springe kørslen dér over uden varsel. GitHubs dokumentation er
  uklar om, hvilke commits i et push der tæller.
- **Kun et varsel:** en rød main stopper hverken Vercel eller en merge. Påkrævede checks er stadig udskudt (#397 C4).
- **Prisen:** gratis, så længe repoet er offentligt. Gøres det privat, skal denne kørsel genbesøges først. Kravet fra september om at spare minutter
  er dermed ikke længere grunden til PR-reglerne (R39-35).

## BESLUTTET: importen finder bogens børneklausul ved at se, hvilken klausul der omslutter henvisningen (7b, blokken `import-maaling`, 2026-12-23)

Målekørslen på en prod-kopi viste, at importen ikke kunne oprette en eneste familie med børn, og at én kontrol var for langsom. Testene var grønne, fordi fixturen gav
serveren præcis de tal og det køn, den selv ventede. Blokken `import-maaling` retter tre funktioner ([runbook](runbooks/2026-12-23-7b-maaling-ddl.md)); ingen ny grant.

1. **Ukendt køn i en børnehenvisning er gyldigt.** »2 børn« siger ikke, om det er sønner eller døtre. `private.relation_child_ref` har altid svaret `null`, men parrets formkontrol
   (`private.foraeldre_par_vaerdi_ok`) krævede tekst. Kun `sex` er lempet; tal, sandt/falsk og et manglende felt afvises stadig.
2. **Klausulen er den ene, der omslutter henvisningen.** Importens spænd er kun selve henvisningen (»2 børn: femte slægtled, II, nr. 4–5«), målt i forekomstens tekst.
   Databasens klausul er ofte hele afsnittet, og dens `char_from`/`char_to` tæller fra kildetekstens begyndelse. De to talsæt mødes kun ved et tilfælde. Opslaget bruger nu
   klausulens `post_char_from`/`post_char_to`, som tæller i postens tekst, og kræver præcis én klausul: ingen er `FAMILY_CREATE_KLAUSUL_UKENDT`, flere er
   `FAMILY_CREATE_KLAUSUL_FLERTYDIG`. At de to tekster er ens på stedet, kontrolleres hver gang (`FAMILY_CREATE_KLAUSUL_TEKST`); efter en rettet kildetekst kan de være
   forskellige. Reglen står i den nye private hjælper `private.boerneklausul_observation`.
   - Eksportens mønster tager et mellemrum med foran »Søn:«, når der intet antal står. Det mellemrum ligger mellem to klausuler, så hjælperen ser bort fra blanktegn først i
     spændet. Alternativet, at rette mønsteret, ville ændre alle allerede beregnede spænd og godkendelser.
   - Den fundne klausul bruges kun som fortolkningens kilde (den, læseren ser på familien). Hverken bindingens sha eller fortrydelsen afhænger af den.
3. **Den gældende binding slås op i stedet for at blive ledt frem.** `private.assertion_binding_current` har fået én ekstra betingelse: fortolkningsnøglen skal være
   promotionens egen. Den gjaldt i forvejen, men stod på en måde, hvor databasen sorterede hele fortolkningstabellen for hvert kald. Svaret er det samme i alle grene
   (`tests/sql/test-binding-gaeldende.sql` holder den gamle krop op mod den nye). Funktionen bruges også af redaktionens forslag og af kildetekst-revisionen; de bliver
   hurtigere og svarer som før.

Fixturerne i importtestene bygger nu spændet som eksporten: i postens tekst og altid som et ægte udsnit af klausulen, og `ref` regnes med serverens egen funktion.

**Kendt rest (ikke rettet her):** eksportens mønster er grådigt. Står der to henvisninger i samme post uden en lang tankestreg imellem (fx »Søn: … nr. 6 … 2 børn: … nr. 7«),
bliver de til ét stykke, som ikke kan læses, og børnene ender på et kort. Intet bliver forkert, men der kan komme flere kort end nødvendigt.

## BESLUTTET: fast, ugentlig sikkerhedskopi af database og billeder (2026-12-23)

> Design: [fast sikkerhedskopi](superpowers/specs/2026-12-23-fast-sikkerhedskopi-design.md). Brug: [runbook](runbooks/sikkerhedskopi.md).

- **Svaret på (#423 punkt 26): ét script på projektejerens Mac, ugentligt.** En betalt Supabase-plan er ikke valgt nu; den kan komme oveni
  og dækker ikke billederne. Kopien tager database og billeder, krypteres og lægges to steder.
- **Rytmen er onsdag kl. 22**, med et tjek kl. 9, 13, 17, 21 og ved login. Tjekket siger til, når noget er galt, og tager selv en kopi, når den nyeste
  er over 7 dage. Det gælder først, når projektejeren har kørt `installer`; indtil da startes kopien i hånden.
- **Mac'en kører en installeret udgave, ikke repoet,** så en gren under arbejde aldrig kan ændre kopien. Den tages fra main, og en ny udgave skal
  installeres igen. Prisen er en besked, hver gang værktøjet er ændret på main.
- **Kan værktøjet ikke starte, viser `launchd`-opgaven selv et vindue.** Kendt hul: er Mac'en slukket, eller er opgaverne slået fra under »Tillad i
  baggrunden«, kommer der hverken kopi eller besked.
- **Gamle kopier slettes automatisk:** alle gode gemmes i 30 dage (24/12: så kopien før en prod-ændring overlever). Derefter den nyeste gode pr. uge i 8 uger og den første pr. måned, til de er
  højst 90 dage gamle (24/12, i stedet for et halvt år, så løftet om slettede navne i #783 holder; grænsen i koden er 83 dage, fordi der
  kun slettes ved ugens nye kopi). Aldrig den nyeste gode. Kun efter en ny, kontrolleret kopi. Godkendelsen af designet er godkendelsen af sletningen.
- **Kravet om et restorepunkt i to kopier, den ene krypteret uden for maskinen (2026-10-27, B1), opfyldes af `kopi`.** Nye prod-scripts kalder
  `kraev-frisk`, før de skriver, og stopper uden en frisk kopi. Scripts, der allerede har kørt, ændres ikke. »Slet helt« er først færdig, når der
  er taget en ny kopi.
- **Projektejeren 25/12: et nyt projekt gendannes altid fra den nyeste kopi, der kan læses.** Er noget i den ødelagt, hentes kun det
  fra en ældre. Designet tillod at lægge en ældre kopi op og lukke forskellene bagefter; tre kontroller i træk fandt veje, hvor slettede eller
  skjulte oplysninger kom frem igen. Prisen: er meget ødelagt i den nyeste, tager det længere tid.
- **Forbindelsen til databasen bruger `verify-full`** med Supabases rodcertifikat i mappen, ikke `require`: jobbet kører uden opsyn. Skiftes
  certifikatet, stopper kopien med besked.

## REVIEW 39: teknisk helhedsreview af kode, database og drift (2026-12-23)

> Rapport: [review 39](reviews/39-teknisk-helhedsreview-2026-12-23.md). Fundene følges i #860.

Reviewet har ikke ændret kode, data eller indstillinger. Rækkefølgen i rapportens afsnit 10 er et forslag, ikke en beslutning. Fund til redaktionens
etape 3-7 står i afsnit 11 og bør læses, før de planer skrives. Valg, der venter på projektejeren, står i #423.

**Redaktørens synsvinkel er bevidst udeladt** (projektejeren 23/12): den gennemgås i review 40, når redaktionens etape 2 er bygget (#552).

## BESLUTTET: gæster kan hente hele slægten i to kald (#622 trin 4, del C, 2026-12-23)

> Design og tal: [hele slægten i få, kompakte kald](superpowers/specs/2026-12-23-samlet-hentning-622-design.md), felter og regler:
> [planen](superpowers/plans/2026-12-23-samlet-hentning-622.md).

»Er vi i familie?«, søgningen og stamtræet bruger hele slægten. I dag hentes den side for side, 1.000 rækker ad gangen, så antallet af kald vokser
med databasen. To nye funktioner giver de samme rækker i to kald: `public_slaegt_personer()` og `public_slaegt_familier()`.

- **Anon-adgang:** `anon` og `authenticated` får EXECUTE på begge. Funktionerne er `SECURITY INVOKER` og har ingen egen synlighedsregel: en gæst får
  præcis de rækker, som gæsten i forvejen kan hente i tabellerne. Det bevises række for række for alle lister i `tests/sql/test-person-kreds-622.sh` og igen
  i prod under udrulningen.
- **Ingen parametre,** så et kald kan ikke gøres dyrere, end det er. Svaret vokser med databasen. Hvert kald skal kunne besvares på højst 1,5
  sekunder første gang på en ny forbindelse; en gæst har højst 3. Målt lokalt: højst 0,10 sekund ved 2.000 personer og 0,74 ved 20.000.
- **Kun et skridt på vejen.** Med ti gange så mange personer er »Er vi i familie?« klar efter ca. 9 sekunder mod 17,5-19,7 i dag. Når databasen
  nærmer sig 5.000 personer, eller siden tager over 4 sekunder, skal den i stedet kun hente de to personers forfædre.
- **Version 1 af de to funktioner skal blive, så længe en installeret mobilapp bruger dem** (2026-12-24). Appen har ingen reservevej via tabellerne.
  Mangler de, eller svarer de i en ny form, sletter appen sin lokale kopi og skriver »Appen skal opdateres«: uden dem kan den ikke kontrollere, om en
  person i kopien er blevet skjult. En ny form får derfor nye funktionsnavne. Fjernes de, skal det være et bevidst valg om at lukke ældre apps ude.
  Et tomt svar sletter ikke kopien, for det kan komme fra et mellemled på vejen.
- **Når appen kommer bag betaling:** mister gæster adgangen, beholder appen i dag sin kopi, til den udløber efter 30 dage. Afgør til den tid, om kopien
  skal slettes, når adgangen afvises.

## BESLUTTET: gæster kan hente én persons kreds i ét kald (#622 trin 4, 2026-12-23)

> Design: [personsiden henter kun sine egne data](superpowers/specs/2026-12-22-egne-data-622-design.md), felter og regler:
> [planen for del B](superpowers/plans/2026-12-22-egne-data-622-del-b.md).

- **To nye funktioner for `anon` og `authenticated`:** `public_person_kreds(bigint)` og `public_person_koordinater_for(bigint[])`. De erstatter
  læsning, gæster allerede har gennem tabellerne og `public_person_source_coordinates()`, og viser ikke mere. Når web og app kommer bag
  betaling, lukkes de sammen med tabellerne.
- **Kredsen er `SECURITY INVOKER` og har ingen egen synlighedsregel:** tabellernes regler afgør hver række. Føj aldrig en kopi af reglen til den.
  Hjælpefunktionen er `SECURITY DEFINER`, fordi de gemte slægtled ligger i `private`; den har samme gate som den fulde liste, også for
  linjernes stiftere. Er stifteren skjult, sendes den næste synlige post i linjen.
- **Aldrig et afkortet svar:** over 10 led `samme_som` eller 600 personer giver fejl `22023`, og klienten henter den fulde model.
- **Stifternes orden står tre steder:** i indekset `ix_person_kilde_koordinat_stifter` og i opslagets to grene (gemt og regnet forfra). Ændres
  den ét sted, skal den ændres alle tre; verify-enheden bliver ellers rød. Uden indekset sorteres hele tabellen i hvert kald.
- Henter `loadModel` en ny kolonne eller et nyt filter, skal kredsen følge med. `web/src/data/__tests__/kredsKolonner.test.ts` bliver rød, når
  kaldene ikke længere er dem, `tests/fixtures/person-kreds-622.json` er lavet med; `tests/sql/test-person-kreds-622.sh` kræver, at databasen
  svarer som filen.

## BESLUTTET: forælder-barn-krydstjekket i 5c-1 godkender et barn, der passer med den ene af to forældre i linjen (2026-12-23)

> Projektejeren 23/12 (#423 punkt 13), aftalt med 7b-sessionen.

- **V-82..V-92 var en falsk alarm.** De er søskende. Faren, nr. 56, står i 5. slægtled, og moren, nr. 70, er hans brordatter i 6.
  Bogen sætter børnene under faren: »11 børn: Sjette (syttende) slægtled, IV, nr. 82‑92«. Der mangler ingen overskrift, og
  forældrene er rigtige.
- **Reglen:** er begge forældre født i linjen, er det nok, at barnet står ét slægtled under den ene (`krydstjek(…, en_passer=True)`).
  Et barn uden en passende forælder i samme linje og afviste klausuler giver stadig alarm.
- **Kun `build_header_manifest.py` slår reglen til** (2018-20 og 1939). Importkædens port er uændret: dér kunne et forkert
  navnepar blive dækket af et rigtigt klausulpar. Skal den ændres, må kun et klausulpar frikende, og først efter 7b's første import.
- **De 11 er ikke placeret endnu.** De står `unresolved`, til en særskilt godkendt prod-kørsel giver dem placering og medlemskab.

## BESLUTTET: fire afgørelser fra #423 — adgang uden betaling, forsidens kort, mor nævnt i kun én udgave, linjernes navne (2026-12-23)

> Projektejeren 23/12, efter en gennemgang af #423. Forsidens våben og linjenavnene er bygget (web og mobil); de to andre er ikke.

- **Uden betaling ses kun en forside og en smagsprøve** med få udvalgte afdøde; resten kræver login (#423 punkt 17, 19 og 22).
  Det bygges, når lanceringen nærmer sig. Følger: »Det er mig« er for brugere med login, og slægtsmodellen må ikke ligge som en
  åben, færdigbygget fil. Om den hentes direkte eller beregnes i databasen, afgøres af målingerne i #622. Betaling ændrer ikke
  reglerne for nulevende (invariant 8). *Åbent:* hvem der er i smagsprøven, og hvordan foreningens medlemmer får adgang.
- **Forsidens personkort viser våben i stedet for en cirkel med forbogstaver** (punkt 20): linjens våben, ellers slægtens. Findes
  ingen af dem, står navnet alene. Kortets billeder bliver nederst, uanset om der er et våben. Indgiftede får ikke ægtefællens
  våben. Gælder web og mobil; våbnet vælges gennem `vaabenOversigt` (2026-12-07). *Hvorfor:* forbogstaverne gentager kun navnet.
  *Fravalgt:* cirklen kun på kort uden billede, og portrættet i cirklen.
- **Nævner den ene udgave kun faren og den anden begge forældre, afgør redaktøren hvert par** i en liste i Redaktionen (punkt 10,
  lukker posten »Delmængde-forældre« 2026-07-29). *Hvorfor:* en automatisk regel kan slå to forskellige personer med samme navn og
  far sammen. Indtil da vises de fortsat som to. De 38 fra juli måles igen, før listen bygges.
- **En linje vises med sit navn uden romertal** (del af punkt 14): »Den grevelige linje af 1673«. *Afløser* pkt. 2 i posten om 6e-2's
  kildeetiket (2026-11-13), »linjens navn vises altid med romertallet«.
  - Romertallet kommer med, når to linjer i samme slægt ellers ville hedde det samme, og når linjen kun har et nummer.
  - Kildehenvisninger beholder det (»DAA 1939, s. 49 · IV, nr. 3«), så posten kan findes i bogen.
  - For nye slægter fastlægger redaktionen linjernes navne ved importen.
  - *Hvorfor:* IV og V er byttet om mellem 1939 og 2018-20, så tallet kan vildlede, og Reventlow-linjerne har hver sit navn.

## BESLUTTET: slægtled og bognumre gemmes færdigberegnet og bygges om ved commit (#622 trin 3, 2026-12-22)

> Design og tal: [gemte slægtled og bognumre](superpowers/specs/2026-12-22-slaegtled-gemt-622-design.md).

- `private.person_kilde_koordinat` er en afledt tabel (invariant 4): skriv den aldrig direkte. **Synligheden gemmes ikke**, den afgøres
  ved hver læsning i `public_person_source_coordinates()`, så en person, der markeres levende, forsvinder straks.
- Skrivninger i de 16 tabeller, beregningen læser, sætter et mærke, og samme transaktion bygger tabellen om lige før commit. Så længe et
  mærke står, regnes svaret forfra. En fejl i ombygningen vælter derfor hverken redaktørens rettelse eller svaret.
- **`pg_cron` er fravalgt:** en baggrundskørsel giver et vindue med langsomme svar efter hver rettelse og endnu en ting at passe.
- **Beregningen må ikke læse en 17. tabel uden trigger.** Ændres en af de syv funktioner, `private.koordinat_version()` nævner, skal
  samme blok slutte med `private.koordinat_genopbyg()`. Glemmes det, regnes svaret forfra (langsomt, men rigtigt), og verify-enheden
  `slaegtled-gemt-622` bliver rød.

## BESLUTTET: når udgaverne er uenige om moderen, svares der på det sikre slægtskab (#820 R38-11, 2026-12-22)

- Er to udgaver enige om faren, men uenige om moderen, bærer faren slægtskabet i »Er vi i familie?«. De to mulige mødre tæller
  ikke som hver sin forbindelse, så to brødre er »Brødre«, ikke »Dobbelt brødre« eller »Omstridt«. Det samme gælder omvendt.
- Uenigheden står under svaret (`uenighedsTekst` i `@daa/core`, fælles for web og mobil) med det, hver udgave nævner. Om to er
  hel- eller halvsøskende, bindes til moderen og ikke til udgaven, fordi udgaven måske intet siger om den anden søskende.
- En vej, der kun går gennem en af de mulige mødre, er stadig »Omstridt«. Et ægte dobbelt slægtskab er stadig »Dobbelt«.
- Fravalgt: at nyeste udgave bestemmer (ingen har afgjort, at den har ret), og »Omstridt« foran et slægtskab, der er sikkert
  gennem faren.

## BESLUTTET: appen viser aldrig eksempelpersoner (#820 R38-15, #423 punkt 21, 2026-12-22)

- Kan Aarbogen hverken hentes eller vises fra telefonens lokale kopi, siger appen »Aarbogen kunne ikke hentes« med »Prøv igen«.
  Før viste den fem indbyggede eksempelpersoner, som kunne forveksles med Aarbogen.
- En lokal kopi går stadig forud for beskeden. Læserens gemte valg (»mig«, fokus og links) røres ikke af en fejl.
- Et byg uden `mobile/.env` siger, at filen mangler, og har ingen »Prøv igen«, fordi det aldrig kan lykkes.

## BESLUTTET: de tre synlighedsregler skrives i plpgsql (#622 trin 2, 2026-12-22)

> Design og tal: [adgangsreglen](superpowers/specs/2026-12-22-adgangsregel-622-design.md).

- `person_offentlig`, `family_offentlig` og `entitet_offentlig` er plpgsql, så databasen genbruger planen i stedet for at lægge en ny for
  hver række. Betingelserne er de samme, og ingen kan se flere eller færre personer. Målt lokalt: 2-3 gange hurtigere.
- **En gemt kolonne »offentlig« er fravalgt:** den ville være en ekstra kopi af reglen, og en glemt opdatering kunne vise en nulevende.
- **Kopien i `db-migrations.sql`** (`$media_rls_migration$`) skal være den samme som i `db-rls.sql`; upgrade-testen fanger en afvigelse.

## BESLUTTET: fortryd og historik i redaktionen på web (#552 etape 1, 2026-12-22)

> Plan: [etape 1, PR 3](superpowers/plans/2026-12-21-redaktion-etape1-pr3-web.md). Ingen databaseændring. Gælder web, når
> PR'en er merget; mobilen følger i #781. Projektejeren kan ændre afgørelserne.

**Hvornår redaktøren får »Fortryd«**

- **Gamle samlede ændringer, der rører flere poster** (16 + 19 i prod), får »Fortryd«, hvis de har en kendt handling, men
  altid med et spørgsmål først. Spørgsmålet nævner de berørte **personer, godser, steder, organisationer og billeder** og
  antallet af dem; familier, slægter, linjer, våben og kilder hverken nævnes eller tælles. Ændringer uden kendt handling får
  aldrig knappen. **Undtagelsen er udgivet og tilbagetrukket tekst:** den har ingen kendt handling, men sin egen fortrydelse,
  når databasen giver lov til den (`kan_fortrydes`). En ændring fortrydes altid helt, og der er intet loft over antallet: et
  loft ville også ramme en ny, lovlig flytning af mange oplysninger.
- **De syv bogforbindelser uden for spærringen** (`henviser_til` 4, `fejlpost_af` 2, `gren_af` 1) får ingen slette-knap
  noget sted. Databasen ændres ikke.
- **Kun handlinger, som en SQL-test har fortrudt, får knappen** (`tests/sql/test-tillid-historik.sql`; drifttesten holder
  listen i `packages/core/src/fortrydelse.ts` i trit). Det gælder også »Slet sted« (`red_slet_sted`), som derfor kan
  fortrydes fra kvitteringen. Tekstpublicering har sin egen fortrydelse og står uden for listen (se ovenfor).
- **Løftet i spørgsmålet før en handling er forsigtigt.** En handling, der aldrig kan fortrydes, siger »Kan ikke
  fortrydes.«; en handling, koden ikke kender, siger »Kan ikke fortrydes herfra.« De seks slags sletninger, hvor der før
  stod »Kan normalt fortrydes«, siger nu »Kan fortrydes« (projektejeren 22/12; forbeholdet gjaldt #784, som er rettet). To spørgsmål i »Sammenlign udgaver« henviser til historikken på personens side, fordi ændringen
  ikke står i en historik på den side, man er på. En slettet minihistorie med kilder kan fortrydes igen (#784), så der er
  ikke længere nogen særtekst for den.

**Hvad redaktøren ser efter en ændring**

- »Fortryd« og »Se historik« vises sammen. Efter »Skift sted« går »Se historik« til den person, der var åben, ikke til det
  nye sted.
- Har ændringen ingen post at gå til (fx et slettet sted), er knappen i kvitteringen den eneste vej tilbage. Derfor prøves
  opslaget én gang til, hvis det fejler, og derefter står der »Prøv igen«. En fortrydelse i øvetilstand erstatter heller
  ikke den kvittering.
- **Et svar, der ikke er kommet efter 30 sekunder,** behandles som tabt: for de fleste ændringer slås der op, om den blev
  gemt. Det gælder også kvalitetsarkets OCR-rettelse. Kaldet afbrydes ikke. Undtaget er bl.a. handlinger i flere trin
  (upload, erstat fil, udrensning og tekstpublicering med dens fortrydelse), hvor redaktøren bedes se efter selv, og fuld
  personsletning og identitetsafgørelsen af en kildepost, som har deres egen fejlhåndtering uden opslag.
- **En gemt ændring kaldes aldrig en fejl.** Er den fundet, men svaret tabt, hedder vinduet »Ændringen er gemt«, og
  formularen lukkes, så det samme ikke gemmes to gange. Er udfaldet ukendt, hedder det »Vi ved ikke, om ændringen er
  gemt«, og teksten bliver stående.
- **Ved logout midt i en handling** står der kun »Ændringen er ikke gemt«, når intet skrivekald er sendt; ellers »Se efter,
  om ændringen er gemt«.
- En publicering uden linjer hedder »Publicerede N personer«, og en tekst, der er taget ned, kaldes aldrig publiceret.
- På Steder lukker enhver fortrydelse fra kvitteringen dialogen »Læg sammen« (der spørges først, hvis noget er udfyldt).
  Retningen regnes aldrig om i en åben dialog.
- Kontakten i topbjælken hedder altid »Øvetilstand«; om den er slået til, ses på dens udseende og på båndet under bjælken.
  Redaktøren starter med den slået fra.

**For fremtidig kode**

- Én brugerhandling har én nøgle (`x-daa-handling`), og delkald deler den. Et nyt forsøg efter et ukendt udfald får en
  **ny** nøgle, ellers kan et sent landet første kald få det nye til at ligne gemt.
- Web bruger ikke længere `hist_for_subjekt`. `hist_for_subjekter` bliver: oversigten over matchbeslutninger bruger den.

## VALGT: Vercel bygger kun main, og en prøveudgave kun på bestilling (2026-12-22)

Den 22/12 nåede vi Vercels byggegrænse: 82 udgivelser på en dag, hvoraf 54 var prøveudgaver af grene. To mergede PR'er
(#826 og #832) kom derfor ikke på hjemmesiden samme dag.

- `web/vercel.json` slår automatiske udgivelser fra for alle grene undtagen `main` og `preview/**`.
- Skal en gren ses med rigtige data før merge, skubbes den også som en prøvegren:
  `git push origin HEAD:preview/<navn>`. Hvert push dertil er ét byg.
- Valgt frem for `ignoreCommand`, fordi den først afbryder, når udgivelsen er oprettet.
- Grene fra før ændringen bygger stadig, indtil `main` er flettet ind i dem, da Vercel læser filen fra grenen selv.

## BESLUTTET: læseren vælger mellem mandslinje og kvindelinje i Slægt (2026-12-22)

> Design og de fravalgte løsninger: [mandslinje og kvindelinje](superpowers/specs/2026-12-22-kvindelinje-i-slaegt-design.md).
> Gælder mobil, Dit stamtræ → Slægt. Familie, Aarbogen, profiler, slægtskabsberegningen og web er uændrede.

- **Mandslinje er standard** og følger samme regler som før. I Kvindelinje står mor først i hvert led; far nås stadig med et swipe.
- **Linjen stopper ved mor, når hendes forældre ikke er registreret.** Sporet går ikke videre over far, for så ville det
  ikke være en kvindelinje. Er der ingen mor, bruges far.
- **Nedad** foretrækkes døtre med egne børn i Kvindelinje, som sønner med egne børn i Mandslinje.
- **Kvindelinjerne er korte,** fordi Aarbogen følger mandslinjen: 12 % af dem med kendt mor har mindst to led op i mors
  linje mod 80 % i fars (prod 22/12). Det vises som en note ved »MOR«, ikke skjult.
- **Vælgeren afløser hjælpeteksten** om generationer og søskende; der er ikke plads til begge på en lille telefon.
- Valget gemmes på enheden, også uden login. Skift nulstiller læserens far/mor-swipes, men beholder personen.

## BESLUTTET: læsernes hastighed måles uden at sende, hvem de ser på (#622, 2026-12-22)

> Design: [hastighed, trin 1 og 2](superpowers/specs/2026-12-22-hastighed-trin-1-2-design.md).

- **Vercel Speed Insights** er bygget ind på web og gør intet, før projektejeren slår den til i Vercel. Den er valgt, fordi den kører på sidens
  egen adresse (CSP'en er uændret) og hverken bruger cookies eller gemmer noget hos læseren.
- **Kun sidetypen sendes** (`/person/[id]`, `/soeg`), aldrig person-id, valgte personer i »Er vi i familie?« eller søgeord. Scriptet
  sender desuden navnet (id og klasse) på det element, der flyttede sig. Læsersidernes elementer må derfor ikke få et id med en persons
  nummer eller navn. Redaktionens har det; den måles ikke, og har den været vist, stopper målingen, til siden genindlæses.
- **En ny sidetype** skal føjes til `sidetypeSti` i `web/src/maaling.ts`; ukendte adresser sendes ikke. `Referrer-Policy` er strammet til
  `strict-origin`, så browseren heller ikke sender adressen med.
- **Begrænsning:** den gratis udgave viser én samlet karakter pr. sidetype. Før/efter-tal kommer derfor fra egne målinger.
- **»Ved ikke« er ikke »ingen«:** kan steder, billeder eller kortdata ikke hentes, siger siden det, og svaret gemmes ikke. Billeders kreditering
  står altid synligt på siden, også på telefonen, hvor teksten ved miniaturen er kortet af.

## REVIEW 38: helhedsreview af web og mobil (2026-12-22)

> Rapport: [review 38](reviews/38-helhedsreview-web-mobil-2026-12-22.md). Fundene følges i #820.

Reviewet har ikke ændret kode, data eller indstillinger. Rækkefølgen i rapportens afsnit 12 er et forslag, ikke en beslutning. To valg venter
på projektejeren og står i #423: om mobilen skal vise eksempelpersoner uden net (afgjort 22/12: nej, se øverst), og om gæsternes grundmodel må ligge i en færdig fil.

**#622 er ikke længere parkeret:** projektejeren er villig til at arbejde med hastighedsissuet nu (22/12). Det ændrer pausen fra 3/12. Forslag til trin og et
åbent designspørgsmål står i rapportens afsnit 13; selve ombygningen kræver design og plan først.

**Fast regel fra reviewet:** repoet er offentligt, så sårbarheder, der ikke er rettet, skrives ikke i rapporter, issues, PR'er eller
commits. Rapporten nævner kun antal og alvor; detaljerne holdes lokalt hos projektejeren.

## BESLUTTET: Bardenfleth (DAA 1948) er næste slægt efter 7b, og alle poster skal med (2026-12-22)

> Projektejerens ja 22/12 til forundersøgelsen: »du skal ikke kun fokusere på de sikkert døde — vi skal have alle
> posterne med«. Design: [forundersøgelsen](superpowers/specs/2026-12-22-bardenfleth-forundersoegelse-design.md).

- **Kandidat:** Bardenfleth-stamtavlen i DAA 1948, PDF-side 516-542. Foreningens accept (2026-10-28 pkt. 3) gives af
  projektejeren for denne kandidat. Roadmapets aktive mål er uændret (7b); her laves kun forberedelsen.
- **Alle poster skal med,** også personer, der kan leve i dag. Det går ud over 7b, hvor levende personer er et ikke-mål
  (spec §2). Invariant 8 gælder uændret: en person uden kendt død oprettes som levende og er skjult for læsere, til der er
  samtykke eller en kendt død. En post udelades aldrig stiltiende; kan den ikke oprettes, står den på en liste.
- **Modellæsning:** beslutningen 2026-12-02 udvides fra OCR-øvelsen til forberedelsen af importen: segmentering,
  personliste og kontrol. Samme 27 sider, samme sha256, stadig kun Claude. Teksten må ikke sendes til andre leverandører,
  heller ikke i reviews. **Faktaudtrækket laves også af Claude** (projektejerens ja 22/12), så teksten ikke når flere
  leverandører. 7b's kørsel bruger OpenAI-modeller og skal udvides. De 6, der kan leve i dag, går ikke gennem udtrækket;
  deres oplysninger indtastes og kontrolleres i hånden.
- **Ægtefæller (projektejerens ja 22/12):** en ægtefælle regnes for levende og er skjult, medmindre bogen har en død, eller
  årstal viser, at personen er født senest 1906. Målt: ingen af de 53 kan leve i dag.
- **Projektejerens svar på personlisten (22/12, arkets sha256 `d2f32489…ba4485`):**
  - De 6, der kan leve i dag: »ved ikke«. De oprettes som levende og er skjult for læsere, til en død er kendt.
  - Linje B's stamfader og `A.2.-.4` er **én person**, og vielsen med sønnens mor vises som sandsynlig.
  - Det nummer, bogen bruger to gange, vises som **4a og 4b**. Bogens trykte »4« bevares i kildeteksten.
  - Indledningens ældre slægtsfølge (7 led, trykt s. 6) oprettes **som personer**. Bogen gengiver den efter et ældre værk;
    årstal i parentes er år, hvor personen er nævnt, ikke fødsels- eller dødsår (invariant 5).
- **Rækkefølge:** ingen databaseændring, profilregistrering eller prøveimport, før 7b's første import er kørt.
- **Repoet er offentligt:** bogtekst, navne og personlister ligger kun i den gitignorerede `work_1948_bardenfleth/`. I
  repoet står kode, opdigtede testdata, antal og kontrolsummer.

## VALGT: rensning af navne i ændringsloggen og frist for sikkerhedskopier (#783 trin 2, projektejeren 2026-12-22)

Ikke bygget endnu; afgørelserne er rammen for trin 2.

- **Hele den gamle tekst fjernes** på de steder, redaktøren vælger, ikke kun navnet: sammenhængen kan ellers afsløre personen, og historikken viser
  alligevel ikke gamle tekster. I et ændringssæts overskrift fjernes kun navnet. Den nuværende tekst røres ikke.
- **En renset tekst mister sin fortrydelse.** Det gælder kun de tekster, redaktøren renser. Ellers kan »Fortryd« hente navnet tilbage.
- **Sikkerhedskopier gemmes i højst 90 dage.** Et slettet navn er dermed også væk fra kopierne senest 90 dage efter sletningen. Eksisterende
  kopier slettes først, når projektejeren har set en målt liste og sagt ja.

## VALGT: redaktøren ser, hvor navnet bliver stående i ændringsloggen efter en fuld sletning (#783 trin 1, 2026-12-22)

En fuld personsletning fjerner personens egne rækker i `change_event`, men ikke navnet i gamle tekster om andre (opdigtet:
»enke efter Anders Eksempel« i en titel, der siden er slettet). Dialogen »Slet helt« viser nu de steder.

- **Egen læsefunktion, `red_person_navn_i_log`,** og ikke et felt i `red_slet_person_helt_preview`. Forhåndsvisningen genberegnes under
  sletningens låse og bindes af en sha256, og den har alene taget 7,2 s i en kold base (grænsen er 8 s). En langsom søgning må
  ikke spærre for en sletning, og en ny logpost om en anden må ikke afvise den.
- **Redaktøren ser et uddrag af teksten** (op til 60 tegn på hver side af navnet) og hvem den handler om. Historikken skjuler de samme tekster, men
  uden uddraget kan et menneske ikke afgøre, om det er den rigtige person. Kun rollen `redaktion` kan kalde funktionen.
- **Der søges efter** personens navn nu og tidligere med linjens slægtsnavn, fornavnene med fødenavnet, og første fornavn +
  slægtsnavn eller et tidligere navn eller giftenavn, som det står (alle mærket som et muligt fund). 153 personer i prod er født i
  linjen og har et andet efternavn i bogens navn (22/12). 1103 af 2025 personer i prod har ikke slægtsnavnet i bogens navn (22/12). Uden både fornavn og
  slægtsnavn søges der ikke, og det siger dialogen.
- **Kendt rest, låse:** søgningen læser loggen. Lukkes et importvindue i de samme sekunder, venter importen på søgningen, og en
  samtidig sletning venter på importen og kan ramme sin låsegrænse på 5 s. Den afvises da uden at ændre noget og kan prøves igen.
- **Kendte rester:** fornavne uden slægtsnavn søges ikke (de ville ramme alle af samme fornavn og skjule de rigtige fund).
  Kun nogle af fornavnene, en titel midt i navnet, stavevarianter og omskrivninger (»hans enke«) findes ikke. Er personen selv bruger, bliver brugernavnet stående på egne ændringer. Levende tekster dækkes som før af kontrollisten i
  forhåndsvisningen. Sikkerhedskopier er ikke med. Selve rensningen er trin 2: afgjort (se ovenfor), men ikke bygget.
  Et navn i bindestregsnavne (»Lund-Jensen«) vises som fund. Er en person i linjer med to forskellige slægtsnavne, kendes slægtsnavnet ikke,
  og kun navnet, som det står, søges (0 personer i prod 22/12).

## VALGT: fortryd genskaber en forælder før det, databasen selv slettede med (#784, 2026-12-22)

Slettes en minihistorie med kilder eller en forbindelse, som en minihistorie peger på, ændrer databasen selv kilderne eller
linket bagefter (`ON DELETE CASCADE`/`SET NULL`). Fortryd gik loggen igennem baglæns og prøvede derfor at genskabe kilden før
historien (23503).

- **Vej A valgt:** `red_fortryd_change_set` tager en sådan afledt hændelse lige efter sin forælder. Vej B (skriverne rydder selv op
  før sletningen) ville ikke hjælpe sletninger, der allerede står i loggen.
- **Ingen anden rækkefølge ændres.** En hændelse flyttes kun, når rækken mistede henvisningen, *efter* at forælderen blev slettet i
  samme sæt (og ikke genindsat). Det kan kun en kaskade gøre, og de hændelser fejlede altid før.
- **Fast liste med vagt:** seks fremmednøgler, også `fact_stedform.fact_id`, som havde samme fejl. Verify-enheden `fortryd-kaskade`
  bliver rød, hvis databasen får en ny kaskade mellem to loggede tabeller, som ikke er på listen.
- **»Fortryd alligevel« (force) giver kun historien dens link igen.** Er historien siden arkiveret, gjort privat eller rettet,
  består det, og er den slettet, kommer den ikke tilbage sammen med forbindelsen.
- **Kendte rester:** fortrydes selve sletningen af en publiceret historie, bliver den publiceret igen, også hvis den i ren tekst
  nævner en person, der siden er slettet helt (samme hul som #783; links afvises), eller nævner en person, der siden er
  registreret som levende. Det sidste gælder også en historie, der aldrig blev slettet. Ændrer én og samme SQL-sætning både forælderen
  og historien, afvises fortrydelsen som før; ingen skriver gør det.
- **Målt i prod 22/12:** 0 minihistorier og 0 ramte ændringssæt.

## BESLUTTET: datoer i faktafelterne skrives ens ved visning; databasen beholder kildens ordlyd (2026-12-22)

> Design: [ensartede datoer](superpowers/specs/2026-12-21-ensartede-datoer-design.md). Gælder web og mobil.

**Reglen.** En dato, der kan læses sikkert, vises ens (»3 Juni 1701« og »03 JUN 1701« → »3. juni 1701«). Kun
skrivemåden ændres: et forbehold, et »?«, et interval eller anden betydning fjernes aldrig, og en dato bliver aldrig mere
præcis end kilden. Forstås teksten ikke, vises den ordret. `date_raw` og `vaerdi_tekst` er uændrede (invariant 1 og 5).

**De fem godkendte valg.**

1. »febr.« vises som »feb.«, som i vielser og på forsiden.
2. »1701 (3. juni)« vendes til »3. juni 1701«.
3. Noten »<udgave> skriver: …« bruger den ensartede form. Det ændrer trin 6e: noten er ikke længere udgavens tekst
   bogstav for bogstav.
4. Leveårslinjen under navnet får samme datoform, og de korte leveår beholder forbeholdet.
5. »o.«, »omkr.«, »omkring« og »circa« vises som »ca.«.

GEDCOM-ordene `ABT`, `AFT` og `BEF` læses desuden som forbehold og dermed som usikre referencer for »s.å.« og »s.d.«.

**Målt på offentlige prod-data 22/12** (`tools/maal-ensartede-datoer`, 914 afdøde personer efter sammenlægning,
1.726 personrækker): 5.847 påstande tjekket, 899 ændret (12 af dem kun i mellemrum), 0 afvigende; teksten uden for
datoerne er uændret. Linjer, ✓ og »skriver« er talt over tre visninger pr. person: ingen ✓ tabt (1.940 → 1.942),
»skriver« 1.722 → 1.720, linjer 10.227 → 10.226 (to fakta med samme dato står nu som ét). »Kun i …« og opløste relative
datoer er uændrede. 19 leveårslinjer er ændret. Der var ingen `ABT`, `AFT` eller `BEF` i de målte data, så de regler er
kun dækket af tests.

**Tilføjet samme dag:** dag og måned uden årstal vises også ens, når teksten ikke rummer andet end et forbehold (»11 Juni« →
»11. juni«). Målt på de samme data mod den første udgave: 65 datoer på siden, 0 afvigende, og ingen linjer, ✓ eller noter er
ændret. Kortet læser desuden fødslen og døden på samme måde som personsiden, når en dåb eller begravelse har »s.d.« eller
»s.å.«.

**Kendt rest (vises stadig ordret på siden).** 29 datoer med en genkendelig måned: 5 med dag og måned adskilt fra
årstallet eller helt uden årstal, 8 med året først inde i en længere tekst eller et spænd, 8 uopløste relative
(»s.å.«, »s.A.«), 5 med to mulige dage eller måneder, 2 spænd og 1 måned + år. Dertil 1 opløst relativ dato med en
læsefejl i dagen. I 2 påstande står den ene dato i kort form og den anden ordret.

## BESLUTTET: redaktionen som ét samlet interface — etape 2-7, og læserne ser redaktionens oplysninger (#552, 2026-12-23)

> Projektejerens ja 23/12. Design: [ét samlet interface](superpowers/specs/2026-12-23-redaktion-samlet-interface-design.md).
> Afløser rækkefølgen fra 22/12. Intet er bygget endnu; reglerne gælder først, når de er i prod.

**Retningen.** Ét arbejdsbord til alle slags poster, et fælles overblik og »Ret« ved linjerne på læsersiden. Menuen er Overblik, Personer,
Godser, Steder, Billeder og Mere, med søgning altid synlig. De gamle skærme lukkes én ad gangen efter særskilt ja.

**Rækkefølgen.** 2: personen. 3: overblik og ny menu. 4: godser og familier. 5: organisationer, våben, linjer og kilder. 6: uenige udgaver og
mulige dubletter. 7: mobilens redaktion. Etape 3-7 får hver sit eget design.

**Læserne ser redaktionens oplysning under bogens ord, med kilde (2c).** Ændrer 12/11, hvor redaktionens valg kun sås i navnet øverst. Bogens
ord er uændret og står øverst. Oplysningen vises, uanset hvilken udgave læseren har valgt. Navn, fødenavn og tilnavn er undtaget.
Redaktørens frie kildetekst vises for læserne og gennemses af projektejeren først.

**En registreret kilde, der ikke er en DAA-udgave, vises som »Kilde: …« uden ⓘ.** Ændrer 1/12 for de kilder; »jf. …« gælder fortsat for DAA.

**Mobilens »+ Tilføj hverv«** åbnes igen i 2e med kilde og bogens ordlyd, ikke først med resten af mobilen (ændrer 22/12).

**»Sammenlign udgaver« bliver ikke et fast værktøj.** 15/11 står. Siden lukkes, når koblingerne er afklaret og publiceringen har en ny plads,
efter særskilt ja.

## BESLUTTET: redaktionen bygges om efter arbejdet — nye etaper 2-5 og tre regler for etape 2 (#552, 2026-12-22)

> Projektejerens ja 22/12. Design: [redaktionen efter arbejdet](superpowers/specs/2026-12-22-redaktion-arbejdsgange-design.md).
> Afløser etape 2-5 fra 20/12; etape 1 er uændret. Reglerne bygges i etape 2 og gælder først, når de er i prod.

**Rækkefølgen.** 2: personen samlet på web. 3: køen »Næste sag« på web. 4: mobil. 5: resten. De nye sider ligger ved siden af de
gamle, og intet menupunkt fjernes uden projektejerens ja.

**Redaktøren må fjerne embeder, redaktøren selv har tilføjet.** Det udvider reglen fra 20/12, som kun gjaldt ejerforhold.
Oprindelsen læses af loggen på samme måde, og bogens embeder er stadig spærret.

**En ny rettelse af redaktørens egen oplysning erstatter den gamle.** Den gamle påstand slettes i samme ændringssæt og kan
hentes tilbage med »Fortryd«. Historikken viser rettelsen; en gammel dato kan læses dér, men ikke en gammel tekst, fordi historikken kun
viser tekst, der stadig findes (21/12). Ellers ser læseren den gamle under »Andre udsagn«, mens den gældende er skjult. Bogens ord slettes
aldrig på den måde, heller ikke når redaktøren har skrevet dem af fra en bog (`citation.kvalitet = 'primær'`).

**Mobilens »+ Tilføj hverv« lukkes til etape 4,** fordi den gemmer uden kilde. Imens tilføjes hverv på web.

**Ikke besluttet:** hvad læseren ser, når redaktionen vælger mellem udgaver eller har en bedre oplysning, og om sammenligning af
udgaver bliver et fast værktøj. Det afgøres med etape 3's design; beslutningerne 12/11, 15/11, 24/11 og 19/12 står.

## VALGT: »Udgaverne er uenige« erstatter kun usikkerhedsordet ved den forælder, uenigheden gælder (#794, 2026-12-22)

Merget i PR #797. Et barn kan have både en udgaveuenighed om den ene forælder og et usikkert bånd til den anden. Mærket træder
derfor kun i stedet for »formodet«/»omstridt«, når den viste forælder selv er blandt de omstridte (`uenigOmForaelder` i `@daa/core`,
brugt i stamtræ og på personside, web og mobil). Ellers står begge dele. Fravalgt: at mærket altid erstatter ordet; det skjulte
et usikkert bånd til den fælles far og brød invariant 7.

## BESLUTTET: en vielse er én række på kortet, og webs livsrejse i fuld skærm kan klikkes (2026-12-22)

Stedets boks (web) og kortfanens ark (mobil) viser en vielse med to synlige partnere som én række (»Conrad … og
Friderica …«, hvert navn sit eget link) i stedet for to løse personrækker; rækken grupperes på de sorterede synlige
partnere. Webs livsrejse i fuld skærm (`MapLightbox`) er ikke længere »ren betragter« (bruger-afklaring 2026-07-05, som
kun stod som kommentar i koden): et klik på et punkt åbner stedets boks med fokuspersonens egne begivenheder som tekst
(»Født 1749«, »Viet med …«) og et link til ægtefællen; et hop til en anden person lukker lightboxen først. Ægtefællen
tages kun fra de synlige partnere (invariant 8). Godssidens minikort er uændret (ét punkt, godset selv), og mobilens
livsrejse-Alert er uændret. Ingen databaseændring. Spec: `docs/superpowers/specs/2026-12-22-kort-vielse-og-klik-design.md`.

Tillæg (PR #801, projektejeren 22/12): **seglets tal tæller rækkerne i stedets boks**, ikke personer, så tallet passer
med det, man ser ved klik (en vielse = 1). Rækkerne bygges ét sted, `kortStedRaekker` i `@daa/core`, som web og mobil
begge bruger. Fravalgt: at beholde persontallet (uenigt med boksen) og at lade kun vielsen tælle 1 (blander personer og
par). Filterpanelets samlede tal forbliver et persontal. I fokusvisning kan boksen bevidst have flere rækker end seglet.

## BESLUTTET: forældrefamilie med én kendt forælder får sin egen redaktørfunktion (2026-12-21)

`red_opret_foraeldrefamilie(p_foraelder)` opretter en `union` med én partner. Vi lod `red_opret_union` være (to
forskellige parter krævet), fordi en valgfri anden part ville svække reglen for ægteskaber og ændre signaturen for
web og mobil. Typen `union` er den neutrale »ukendt slags forhold«, som importen allerede bruger. Funktionen tager
ikke fortryd/slet-låsen (den indsætter kun). Ingen anon-grant. Kendt rest: afbrydes redaktøren mellem oprettelse og
kobling af barnet, ligger en tom familie med én forælder tilbage; den fjernes med fortryd.

## BESLUTTET: fortrydelsen fjerner børneklausulens foreslåede version 1 (7b L1b-rester, 2026-12-20)

> Projektejerens valg »fjern v1« (20/12) på rest (a) i [PR 3's afgørelser](superpowers/plans/7b-l1b/pr3-afgoerelser.md) §15.

Familiewriteren opretter børneklausulens v1 (`proposed`, method `boerneklausul-v1`) og accepterer den straks som v2; fortrydelsen slettede kun v2 og
efterlod én forældreløs v1 pr. fortrudt kørsel. `private.import_fortryd_saet` tager nu også v1 af samme `interpretation_key` med (og dens
observation og part), når importen selv har indsat den, og v2 er i sættet. `familie-accept-v1`'s v1 er et S3-forslag og overlever. Samme
blok `import-l1b-rester` lægger indeks på de tre fremmednøgler `creation_import(source_id)`, `creation_import_fortrydelse(batch_id)` og
`creation_import_udskudt(interpretation_id)`. Skeletinvarianten (`skelet.sql`) kræver nu, at v1 er væk efter en fortrydelse.

Samme blok får tre ting mere (20/12, opgave 2, og 21/12 for (e); ingen ny tabel, ingen ny anon/authenticated-grant). (d) **Tillægsgodkendelse:** `red_apply_reimport_import_godkendelse`
har en gren, når payload har `tillaeg_til` (afgørelsens sha), og delegerer til `private.import_godkendelse_tillaeg`. Et tillæg tilføjer kun dispositionsrækker af art
`identitet`/`doedsgrundlag` for ubundne ægtefælle-personaer af importens egen pakke, som skeletrækker under kørslens egen autorisation (`koersel` skal være
importens nuværende, og autorisationens metadata skal nævne importens `import_id`); en række, der er lig en eksisterende, genbruges (`tillaeg_genbruger`), en afvigende er `IMPORT_GODKENDELSE_DRIFT`.
(b) **Hurtigere fortrydelsesvindue:** `private.import_vindue_vurder` finder kandidater med GIN-indekset `ix_change_event_vindue` (udtrykket over de nøgler, betingelsen kan
ramme) og kører den uændrede betingelse kun på dem; `WHERE`/`ORDER BY`/`LIMIT` er ordret. Differenstest (`test-import-vindue-hurtig.sql`) mod den gamle krop og en skalatest.
**F1b er afgjort med K2:** en ægtefælle med egen hovedpost, der står alene i led A (`ny_person`), kan bindes til en klynge via tillægget; `red_apply_reimport_identity_rule`
og `private.check_import_regel` tillader nu, at oprettelsesposten er `ny_person`, når medlemmet er en relationspersona (ægtefælle uden egen hovedmention); for andre medlemmer kræves
stadig klynge på oprettelsesposten.
(e) **Gatekørsler er aldrig kildens gældende kandidatkørsel (projektejerens valg (a) 21/12):** importkæden registrerer sine gatekørsler (`generator_version` `import-gate-*`, config `{kandidat,sikker,led}`)
som evidens (Task 5, C18), men serveren vælger »kildens nyeste kandidatkørsel« 13 steder, og en gatekørsel ville blive den nyeste og slå Reventlows identitetsspor i stykker (to steder uden at fejle lukket:
stikprøvevagten i `red_afgoer_source_persona` og undtagelsesarkets rækker). Den nye private `private.gaeldende_kandidatkoersel(source_id)` (højeste `run_seq` blandt kørsler, hvis `generator_version` ikke begynder med
`import-gate-`; lukket for PUBLIC, anon, authenticated og service_role; ingen ny grant) erstatter alle 13 opslag i ti funktioner (`red_source_persona_queue`, `red_source_persona_detail`, `red_afgoer_source_persona`,
`write_publication_identity`, `verify_publication_identity_input`, `control_run_status`, `red_register_identity_control_run`, `check_family_corroboration`, `spouse_exception_projection`,
`person_purge_preview_fra_plan`). Præfikset `import-gate-` er en kontrakt med `GATE_VERSION` i `packages/identity-candidates/src/klynge.ts` (kæde-grenen); verify-enheden fejler, hvis en anden funktion vælger
seneste kørsel med `run_seq DESC`. md5-pins for hjælperen, de ti funktioner, de fem tillægs-/vindue-/K2-funktioner, `red_apply_reimport_spouse_create`, relationspersona-skriveren (f) og indeksudtrykket står i verify-enheden `import-l1b-rester`; DDL-fortryd-runbooken ruller alt tilbage.

(f) **To vagter efter dommen over PR #786 (22/12):** `private.check_import_regel` binder kun til en person, der selv er registreret som afdød (`levende=false`; levende og uafklaret afvises med
`IMPORT_REGEL_MAALPERSON_IKKE_AFDOED`, for importen omfatter kun afdøde), og kun når personaens *egne* oplysninger opfylder dødsreglen, eller kørslens godkendelse har et dødskort på det aktuelle grundlag (`IMPORT_REGEL_DOEDSGRUNDLAG`). Før kunne en post om en mulig nulevende (sent eller intet
fødselsår) bindes til en afdød og få sin tekst vist. `private.write_relation_persona` kræver under en importbatch, at hovedpersonaen er importens egen (`IMPORT_PERSONA_FREMMED`);
vejen uden importbatch er uændret. Ingen ny grant.
**Ægtefællers død afgøres i denne import altid på et kort med bogens klausultekst**, også når ægtefællen bindes til en eksisterende person: v3-udtrækket læser fortsat ikke årstal,
så relationspersonaerne får ingen år, og reglen kan ikke opfyldes af sig selv (controllerens valg; kan genbesøges, når årene er talt op på kopien).
**Fællesregel for ægtefæller uden egen hovedpost (Codex-review af #787, 22/12):** de bindes først, når *alle* deres gældende vielser har et udtrykkeligt `{"valg":"familie"}` i kørslen, fra
hovedgodkendelsen eller tillægget. Mangler en række, eller er en vielse disponeret, afviser både `red_apply_reimport_spouse_create` og `check_import_regel` (`red_apply_reimport_identity_rule`) med
`IMPORT_VIELSE_IKKE_FAMILIE`. Reglen står ét sted, i den nye private hjælper `private.import_vielser_er_familie` (ingen grant). Uden den kunne en identitetsrække alene binde ægtefællen og gøre dækningen
grøn, uden at vielsen var afgjort. En køpost (`creation_import_udskudt`) erstatter ikke rækken; den skrives først, når ægtefællen er bundet. `import_daekning` er uændret.
**`aegteskab` i tillægget (projektejerens valg 22/12):** et »nej« til at oprette en ægtefælle skal kunne afsluttes i samme kørsel. Hovedgodkendelsen udelader derfor en vielse, hvis ægtefælle først afgøres i led B
(dækningen er rød, til den er afgjort), og tillægget skriver enten `{"valg":"familie"}` (»ja«, sammen med ægtefællens identitetsrække) eller `{"valg":"disposition","grund":"ikke_oprettet"}` (»nej«). Kun tilføjelser: en ens
række genbruges, en afvigende er `IMPORT_GODKENDELSE_DRIFT`. Kun vielser i importens egne poster, hvor ægtefællen er importens egen, endnu ubundne persona uden hovedpost; aldrig `klausul:`-nøgler eller `person_id`.
For samme ægtefælle udelukker »nej« både en identitetsrække og et »ja« til en anden vielse, i begge rækkefølger og også mod hovedgodkendelsen (`IMPORT_GODKENDELSE_TILLAEG_UDELUKKER`); »ja« kræver en identitetsrække.
Rummer hovedgodkendelsen selv både »nej« og en identitetsrække, vinder »nej« (fællesreglen ovenfor). Et sent »ja« afvises kun, når familien uden vielse er skrevet for netop den hovedpost
(`IMPORT_GODKENDELSE_TILLAEG_FAMILIE_SKREVET`), ikke fordi en anden hovedpost om samme menneske har en familie. En fortrydelse sletter ikke
rækkerne, men en ny kørsel arver dem ikke, så svaret kan være et andet dér. Ingen ny grant.

(g) **Et uafklaret årstal er ikke dødsbevis (kontrol af #787, 22/12):** før kunne et årstal alene fra en `unresolved` fortolkning opfylde dødsreglen (en person med det uafklarede fødselsår 1890 som eneste
oplysning blev regnet for afdød). Nu kræver reglen mindst ét årstal eller dødsfaktum fra en `proposed`/`accepted` fortolkning. Uafklarede årstal kan fortsat kun blokere: et uafklaret sent år gør reglen
uopfyldt. `private.persona_aar_og_faktum` giver et år, der kun står i uafklarede fortolkninger, med minus, og `private.person_from_persona_grundlag` lægger dem i det nye felt `aarstal_uafklaret`, som indgår i
grundlagets sha. `aarstal` er stadig alle år. Feltet findes kun, når der er sådanne år, så sha'en for alle andre personaer er uændret. Et dødskort gælder derfor ikke længere, når et årstal er blevet uafklaret
eller afklaret siden kortet. Hvilke `person.*`-felter der giver årstal, er uændret. Signaturerne er de samme, så de tre kaldere (`red_apply_reimport_person_from_persona`,
`red_apply_reimport_spouse_create`, `check_import_regel`) er ikke ændret. Python-spejlet (`build_import_manifest.doedsgrundlag`) følger med i PR #786.

Kommentaren i `red_apply_reimport_family_create` (»v1 … overlever fortrydelsen«) blev forældet her; den er rettet med blokken `import-maaling` (2026-12-23).

## BESLUTTET: bogens udsagn kan ikke slettes, men redaktionens egne ejerforhold kan trækkes tilbage (#552, 2026-12-20)

> Projektejerens beslutning 20/12. Design: [redaktionens etape 1](superpowers/specs/2026-12-20-redaktion-etape1-tillid-design.md),
> afsnit 3 og 3b.

**Reglen.** `red_slet_relation` afviser med `RELATION_BOGENS_UDSAGN`, når forholdet går fra en person til en
organisation, et gods eller en historisk begivenhed, eller fra et gods til et gods, og mindst én uforanderlig påstand er
bogens. Er bogen læst forkert, rettes det; det slettes ikke. Billeder, samme-person-koblinger og tilføjelser uden påstand
slettes som før. Et ejerforhold, som redaktionen selv har tilføjet med `red_tilfoej_ejerforhold`, kan trækkes tilbage.

**Undtagelsen fra invariant 1.** Påstanden overskrives ikke: hele udsagnet slettes i ét logget sæt, som kan fortrydes.
`red_slet_oplysning` afviser stadig at fjerne en uforanderlig påstand fra et forhold, der bliver stående.

**Oprindelsen læses af loggen (`private.relation_oprindelse`), ikke af et nyt flag.** Påstanden er `uforanderlig = true`
i begge tilfælde. Den er redaktionens, når ét ændringssæt med operationen `red_tilfoej_ejerforhold` opfylder tre krav:

1. Sættet indsætter påstanden.
2. Sættet indsætter også selve relationen. Ellers kunne en bogpåstand, der logges i et genbrugt sæt, ligne redaktionens.
3. Sættet indsætter relationens konklusion med `blaastemplet_af = 'Redaktør (ejerforhold)'`, som kun
   `red_tilfoej_ejerforhold` skriver. Ellers kunne en kopi, der genbruger sættet i samme transaktion, ligne redaktionens.

Alt andet er bogens, også en påstand uden fundet oprettelse. Fejl går altså mod beskyttelse.

**Kopier og »hører under« forbliver spærret.** `red_kopier_ejerforhold` og `red_hoerer_under` gengiver bogens udsagn. En
fejlagtig kopi fjernes ved at fortryde dens oprettelse, og teksten for `ESTATE_HOERER_UNDER_INDBYRDES` siger nu det.
Undtagelse: en kopi af et forhold, som først er rettet med `red_ret_ejerforhold`, arver rettelsens foranderlige påstand og
har ingen uforanderlig; den regnes som »ingen« og kan slettes (fortrydeligt). Ingen skærm laver kopier.

**En oprettelse med en senere bogpåstand kan ikke fortrydes.** Fortrydelsen sletter kun sættets egne rækker, så
`guard_relation_evidence_delete` afviser den, også med `force`. Det er meningen: bogens påstand må ikke miste sit forhold.

**Kendt rest.** Trækkes et ejerforhold tilbage, tilføjes igen, og fortrydes tilbagetrækningen, står det to gange. Der er
ingen unik-begrænsning på relationer. Det rettes ved at trække det ene tilbage.
Sletter to sessioner samme forhold samtidig med `red_slet_relation` og `red_slet_oplysning`, kan den ene afvises med
`40P01` (deadlock) uden tab af data. Ingen skærm kalder `red_slet_oplysning` på et forholds påstand; det hører til #397 R37B-6.

**Kendt rest: syv forbindelser med uforanderlig påstand er uden for spærringen.** Målt i prod 21/12: person til person `henviser_til` (4) og
`fejlpost_af` (2) og linje til linje `gren_af` (1). Ingen skærm på web eller mobil kan slette dem i dag, og ingen må tilbyde
det; afgjort 2026-12-22: ingen slette-knap (øverst i dette dokument). `samme_som` og `ikke_samme_som` har egne funktioner og er med vilje uden for.

**Historikken viser kun tekst, der stadig findes.** `red_historik` og `red_min_handling` viser en navne- eller titeltekst kun, når
netop den tekst stadig står i en levende række (og en faktatype eller rolle kun, når ordet er kendt), fordi personsletningens
forhåndsvisning ikke ser teksten i `change_event`; prisen er, at den gamle ordlyd af en slettet eller stavefejlsrettet titel, og det
gamle navn på en omdøbt eller slettet post, ikke vises i historikken.

## BESLUTTET: fortryd af en hel import — vindue, personsletning og kortredaktøren (7b L1b PR 3, 2026-12-20)

> Projektejeren godkendte 20/12 de foreløbige afgørelser fra PR 3 (#732). Detaljer og begrundelser:
> [PR 3's afgørelser](superpowers/plans/7b-l1b/pr3-afgoerelser.md) (B55, B55a, B55b, B62, B63 og §15).

**Kortredaktøren efter 14 dage.** `private.kortred_7b_aaben` svarer ikke længere »åben« 14 dage efter importens
`publiceret_at`. Steder, som en import har skrevet, låses derfor ikke for kortredaktøren for altid, selv om ingen kalder
`red_luk_import_vindue`. En fremmed ændring inden 14 dage låser stadig, hvilket er den sikre retning. Funktionen stammer fra
blokken `steder-navneform`; den bloks DDL-fortryd kan ikke bruges efter L1b og er markeret forældet.

**Personsletning går forud for en åben import (B55, B55a, B55b).** Personsletning (GDPR) af en offentlig partner eller en
ægtefælle, som importen har oprettet, må ændre en aktiveret eller skjult import: importens vielse og dens egne promotions
slettes med personen. Purgens change_set lukker importens fortrydelsesvindue, så importen derefter ikke kan fortrydes
automatisk. Importens egne familier blokerer stadig; brug fortryd.

**Slægtens skelet kan ses før aktivering (B62).** `slaegt`, `lineage` og `family` er offentlige opslagstabeller uden
personoplysninger (db-rls.sql §1), også for en import, der endnu ikke er aktiveret. Personer, medlemskaber, fakta,
relationer og narrativer er skjult, indtil importen aktiveres.

**Personsletning når personer, som en fortrydelse har slettet (B63).** `red_slet_person_helt` og dens preview accepterer et
id uden `person`-række, når id'et har spor i fortrydelsens kopier, i `reimport_event.canonical_person_id` eller i
historikken. Kun disse spor tages, under samme lås-, preview- og manifestkontrakt. Det udvider gaten i prod.

**Fortrydelse spærres af læserspor (B53, bevidst).** Et bogmærke, en note eller et forslag på en importperson spærrer
fortrydelsen, til rækken er fjernet i hånden: fortryd må aldrig fjerne noget, importen ikke selv har skabt.

## BESLUTTET: logout i en anden fane lukker redaktionen straks, og ugemt tekst tabes (#763, 2026-12-20)

Redaktionen viser data om levende personer. Ophører login, i en anden fane eller fordi det er udløbet, lukker
arbejdsbordet derfor med det samme, og login-skærmen forklarer hvorfor. Projektejeren valgte det, selv om ugemte
rettelser går tabt. Et brugerskift giver et nyt arbejdsbord; fornyet login for samme bruger rører intet.

Fravalgt: `signOut({ scope: 'local' })` som løsning på logout med udløbet login uden netforbindelse. Det hjælper ikke,
fordi supabase-js vender tilbage med fejl, før den lokale session fjernes. Tilfældet står som kendt rest.

## BESLUTTET: »Er vi i familie?« nævner ægteskab og linjer, når der ingen fælles ane er (#444, 2026-12-20)

> Afgør #423 punkt 18.

»Aarbogen viser ingen forbindelse« var misvisende for ægtepar og for personer fra hver sin linje. Uden fælles ane gælder
nu i denne rækkefølge: **ægtefæller** får overskriften »Ægtefæller«; personer fra **hver sin linje** får linjerne nævnt og
at vide, at Aarbogen ikke viser, hvordan linjerne hænger sammen; ellers den gamle tekst. Er der en fælles ane, er svaret
uændret, også for beslægtede ægtefæller. Svogerskab nævnes ikke.

Linjer sammenlignes på den kanoniske nøgle, ikke på navn: samme linje hedder noget forskelligt i udgaverne. Deler to
personer en linje, eller mangler den ene en linje, bruges den gamle tekst frem for et gæt. Web først; mobilen følger i
#444 med samme funktion fra `@daa/core`.

## BESLUTTET: minikort starter på zoom 7; Livsrejse-kortet åbner i fuld skærm som lag over siden (2026-12-20)

Ét sted alene gav et udsnit på byniveau (zoom 10,5), hvor man ikke kunne se, hvor i landet stedet lå. Projektejeren
valgte landsdelsniveau for alle minikort og deres fuldskærm, på web og mobil (fælles `MINI_MAX_ZOOM` i
`packages/map-style`); først zoom 8, efter telefontest 7. Mobilens minikort forbliver låst, så siden ruller; et tryk
åbner kortet i fuld skærm som et `Modal`-lag over personsiden (som billedvisningen), ikke som egen side, og et tryk på
et sted virker som før. Fravalgt: zoom direkte i minikortet (rulning flytter kortet) og en selvstændig kortside
(ny rute, punkterne hentes igen). Skyggerne under usikre steder vises først fra zoom 10 og ses derfor kun ved indzoom.
Spec: `docs/superpowers/specs/2026-12-20-livsrejse-fuldskaerm-og-startzoom-design.md`.

## BESLUTTET: personsiden viser vielsesstedet efter samme regel som kortet (#737, 2026-12-20)

> Lukker undtagelsen for vielser i beslutningen om #731 (2026-12-19).

**Stedet** er den nyeste udgaves; nævner den intet sted, bruges den næste udgaves. Er en anden udgave uenig, står det i
en note med samme ordlyd som ved personens egne begivenheder. Ligger det ene sted under det andet, kommer der ingen note.

**Datoen** vælges som før: den mest præcise vinder. Dato og sted kan derfor komme fra hver sin udgave.

**Udgaven** udledes af kilderne på vielsens påstande. Kan den ikke afgøres entydigt, og er stederne uenige, vises
hverken sted eller note frem for et gæt. Målt i prod 20/12: alle 292 vielser med sted har præcis én kilde.

Reglen ligger i `packages/core/src/vielse.ts` og deles af web og mobil.

## BESLUTTET: byejendom som sjette godsart, og ejerforhold med kilde (2026-12-20)

> Ændrer »godserne ryddes op i to niveauer — majorat og gård« (#471, 2026-11-26/28) på ét punkt: hvad der må høre
> under et majorat. Design: [byejendom og ejerforhold med kilde](superpowers/specs/2026-12-20-byejendom-og-ejerforhold-med-kilde-design.md).

**Ny art `byejendom` (»Byejendom«).** Palæer, byhuse og frihuse (fx Det Reventlowske Palæ) er ikke gårde og ikke
majorater. De får deres egen art som en ny række i `vocab` (invariant 2 og 9: ny adfærd er data, ikke en ny tabel).
For læsere opfører en byejendom sig som en gård: den er synlig, og den tæller ikke som majorat.

**`hører_under` tager gård eller byejendom.** Triggerne `private.validate_estate_slags` og
`private.validate_estate_relation` accepterer nu begge arter som den underordnede. Fejlteksten er »skal forblive en
gård eller byejendom«. Det afløser »to niveauer — majorat og gård«: niveauerne er stadig to, men det nederste niveau
kan nu være en gård eller en byejendom.

**Ejerforhold får en kildebundet vej: `red_tilfoej_ejerforhold`.** Den opretter relationen, en uforanderlig påstand
(`uforanderlig = true`), en kildehenvisning via `private.red_kildecitation` (trykt side omregnes til PDF-side) og en
konklusion `afklaret` — i ét ændringssæt, så det kan fortrydes. Den deler låsenøglen `daa-gods-kopi:<person>:<gods>`
med `red_kopier_ejerforhold`, så de to ikke kan oprette det samme ejerforhold samtidig. Den er den kildebundne vej; den
kildeløse vej via `red_tilfoej_relation` på personredigeringen findes stadig og er en opfølgning (issue oprettes).
Webformularen »Tilføj ejer« står i godsredaktionen; mobilens redaktørformular
følger i et eget issue.

**Åbent punkt: 7b-vinduet.** Den nye writer har ingen 7b-vagt, i lighed med de øvrige godsrelations-writere. Det
genbesøges mod 7b L1b (#732), så vinduets regler dækker den, når L1b lander.

**Datalæsning, der indlæses efter deploy: Det Reventlowske Palæ.** Palæet var en del af Grevskabet Reventlow
1685-1776. Begge kilder er DAA 2018-20. Conrad (1644–1708): »til grevskabet Reventlow (3. okt. 1685‑†, oprettet af
Sandbjerg (købt 1673) med Sottrup (købt 1674) og Snogbæk (købt 1674) (alle i Sottrup S., Nybøl H.)) og det
Reventlowske palæ (1682-†)«. Bogen nævner grevskab og palæ i samme »til«-klausul, og »oprettet af« dækker også
palæet (projektejerens læsning 20/12). Conrad Georg (1749–1815): »fik 1776 tilladelse til at sælge palæet mod at købe
jordegods tæt ved grevskabet Reventlow«, hvilket afslutter palæets tid under grevskabet i 1776. Ejerforholdene
lægges ind med `red_tilfoej_ejerforhold` og `hører_under` med `red_hoerer_under` som data efter deploy, med projektejerens ja pr. trin.

**Beslægtet datarettelse i prod samme dag (20/12).** »Grevskabet Sandberg« blev slået sammen med »Grevskabet
Reventlow« (ændringssæt 9765), og grevskabets kortnål flyttet til Sandbjerg (9767).

## BESLUTTET: mobilappen gemmer en lokal kopi af gæstedata (2026-12-19)

> Projektejeren 19/12 valgte vej A (hele læsermodellen fra sidst, kun afdøde), »Henter dit træ …« og 30 dage.
> Design: [mobil-lokal-kopi](superpowers/specs/2026-12-19-mobil-lokal-kopi-design.md); plan samme dato.

**Hvad gemmes.** Efter en vellykket frisk hentning gemmer mobilappen en kopi af læsermodellen (personer, familier,
biografier, hændelser, historier, godser, våben og kortdata, hvis kortet har været åbnet) i appens cache-mappe.
Næste start viser kopien med det samme og skifter stille til friske data. Levende personer og kladder vises først,
når den friske hentning er færdig.

**Kun gæstens udsnit.** Kun en hentning, der kørte på en klient *uden session*, kan blive til en kopi (mærket
`sessionsloes` på resultatet). Det er databasens RLS (`person_offentlig`), der sorterer, ikke appen. Appen tjekker
bagefter fail-closed: et rå `levende`, der ikke er præcis `false`, et `privat = true` eller en person uden rå flag
betyder, at der ikke skrives, og en eksisterende kopi slettes. Kopien er derfor den samme for gæst og redaktør.

**Oprydning.** Efter hver frisk hentning — gæstens og redaktørens — slettes hele kopien, hvis noget i den ikke
længere er offentligt eller er forsvundet: personer, familier, hændelser, historier og medier straks; en biografi,
når personen (med alle sine alias-id'er) er hentet uden bio, også når biografierne kun kom delvist. Skærmen rydder
den samme biografi. Et ældre svar må slette, aldrig skrive. Sletning koster kun én langsom start.

**Frister.** Kopien udløber efter 30 dage. En kopi med huller (biografierne kom kun delvist inden gæstens 3 s-loft)
gemmes, når der ingen bedre findes, og erstattes af den første komplette. Redaktører laver højst ét ekstra
gæsteforsøg i døgnet, noteret før hentningen og startet, når redaktørens egne biografier er landet.

**Persondata på enheden.** Telefonen rummer nu persondata om afdøde (offentlige) personer, ikke om nulevende.
Ingen sletning ved log-ud, fordi kopien er gæstedata.

**#622.** Kopien gør hver start efter den første hurtig, men løser ikke, at første hentning vokser med flere
slægter. #622 punkt 1 (hver side henter kun sine egne data) er stadig skaleringsløsningen.

**Senere: kopi pr. indlogget identitet.** Projektejeren 19/12: en kopi med levende personer for indloggede —
redaktører *og* medlemmer med samtykke — bygges ikke nu, men skal kunne komme. Krav: kopien mærkes med brugeren og
vises kun for den; slettes ved log-ud og brugerskift; ryddes op efter hver frisk hentning (et tilbagetrukket
samtykke forsvinder); kortere frist end 30 dage; en egen skrivevej ved siden af gæstekopien; og en beslutning om
persondata om nulevende på medlemmers telefoner. Bliver aktuelt, når medlemsadgangen med samtykke er bygget.

## BESLUTTET: en biografi med hændelser må forlænges, men aldrig ændres (2026-12-20)

> Projektejeren 20/12. Første smalle undtagelse fra hændelseslåsen (review 37 A2). Låsen selv og afgørelsen fra 3/12 (#600) gælder uændret.

Person 6's biografi (DAA 2018-20, I-103) stoppede efter »Gift 1673«. Resten af posten findes i bogudtrækket, men syv hændelser peger
ind i teksten, og derfor afviste skriveren enhver rettelse.

- **Undtagelsen:** en publiceret tekst med hændelser må revideres, når den nye tekst er den gamle, uændret, med mere bagefter (ikke
  skrevet sammen med det sidste ord), og alle hændelser har en placering inden for den gamle tekst. Så flytter ingen hændelse sig. `private.narrative_kun_forlaenget` afgør det.
- **Samme regel for fortrydelse og historik:** en forlængelse kan føres tilbage, så længe ingen hændelse peger ind i den tilføjede del.
- **Uændret:** ændring af det, der allerede står, afkortning, og fortrydelse af selve publiceringen afvises stadig. #600's 14 tekster
  er ikke omfattet, fordi orddeling rettes inde i teksten.
- **Redaktionsfladen er ikke ændret:** den viser stadig teksten som låst (`text_editable`). Undtagelsen bruges kun gennem skriveren.
- **Kendt rest:** indlæses hændelser (`load_haendelser.R`), netop mens en forlængelse fortrydes, kan en ny hændelse ende uden for
  teksten. Scriptet låser ikke biografien; kør det ikke samtidig med en fortrydelse.
- **Kildeposten I-103 er stadig afkortet** (kildeevidens er uforanderlig). Den hele kildepost kommer med genimporten.

Udføres af `docs/runbooks/2026-12-20-dataaudit-runde3.sql`, som også lægger 1939's eget »† 1660« på 1526.

## BESLUTTET: »afgik 1746« er ikke 948's dødsår (2026-12-20)

> Erstatter afgørelsen af 2026-11-16, hvor 1746 skulle stå ved siden af 2018-20's † 1777. Projektejeren 20/12.

DAA 1939 skriver om 948 (samme person som 202), at hun »afgik 1746 som Hofdame i Plön«. Det er et embede, hun forlod;
DAA 2018-20 har † 23. okt. 1777. Importens »uklart om fratrædelse eller dødsfald« er udtrækkets egne ord, ikke bogens.
Dødsfaktummet (9327) trækkes derfor tilbage. Påstanden slettes ikke, og biografien og hændelsen beholder bogens 1746.
Udføres af `docs/runbooks/2026-12-20-dataaudit-runde2.sql`.

**Samme runbook: ægtefællens oplysninger lægges på ægtefællen.** Første runde fjernede dem fra 108, 116 og 1045, men
tilføjede dem ikke hos 637, 645 og 1526. Hver udgaves ord lægges på udgavens egen række, så uenigheden om 637's dødsår
(† ca. 1620 mod 1939's † o. 1625, på 1492) ses på personsiden. »Levede 1564« bygger kun på ordstillingen i bogen.
1939's eget »† 1660« manglede på 1526, så dødsåret på den sammenkoblede side (662) stod som kun i 2018-20. Lagt på i runde 3.

## BESLUTTET: kortet viser kun nyeste udgaves sted; uenigheden står på personsiden (#731, 2026-12-19)

> Design: [steduenighed](superpowers/specs/2026-12-19-steduenighed-design.md). Projektejeren 19/12.

**B1: kortet og livsrejsen viser kun den nyeste udgaves sted.** Den nyere udgaves forfatter har kendt den ældre og
rettet den. Nævner nyeste udgave intet sted, bruges den ældres. Har nyeste udgaves sted intet punkt, vises begivenheden
ikke på kortet; den ældres punkt træder ikke i stedet, for så stod den et sted, nyeste udgave ikke nævner.

**B2: den ældre udgaves sted slettes eller underkendes ikke.** Påstanden er uændret (invariant 1), og personsiden viser
begge for personens egne begivenheder: linjen har den valgte udgaves sted, og en note siger, hvad den anden bog skriver. Vi ved ikke i det enkelte
tilfælde, om ændringen er en rettelse eller en fejl, så noten dømmer ikke.

**Undtagelse: vielser.** Personsidens familieblok viser kun vielsens dato, ikke stedet. Hvor udgaverne er uenige om
vielsesstedet (40 par af vielser målt 19/12), ses den ældre udgaves sted derfor ikke længere nogen steder for læseren; før
stod det på kortet, når det havde et punkt. Det er bevaret i databasen. **Ophævet 20/12 med #737:** personsiden
viser nu også vielsesstedet og noten.

**Tavshed ved tvivl.** Ligger det ene sted under det andet, står det ene navn i det andet, eller kan kæden af overordnede
steder ikke hentes, meldes ingen uenighed. Prisen er, at enkelte ægte uenigheder kan mangle.

## BESLUTTET: kirken er stedet — navneformer, detalje pr. faktum og serielle stedændringer (#602 steder fase 3, 2026-12-10)

> Projektejeren 10/12 godkendte 328/328 oprydningsforslag (fase 2) og valgte principperne nedenfor. Design:
> [steder-navneform](superpowers/specs/2026-12-10-steder-navneform-design.md) (tre Codex-runder).

**Kirken er stedet.** Kirkedele (kor, kapel, krypt, gravhvælving) lægges sammen med kirken, slægtsgravsteder med
kirkegården. Bogens ordlyd bevares i citatet og som *navneform* på stedet; den del, der præciserer stedet (»koret«,
»Det Kielmannseckske Gravkapel«), er en *detalje* på navneformen. Huse og palæer får ingen adresse i navnet.

**Invariant 1.** At flytte et faktums `sted_id` — ved sammenlægning eller flytning — er identitetsafklaring af en
opslagspost, ikke en ny påstand: påstanden og citatet er uændrede. Ændringen står i et ændringssæt og kan fortrydes.

**Datamodel.** Ny tabel `place_navneform` (kun *alternative* former; `place.navn` er det aktuelle navn; flag `opslag`
for om 7b's S9 må binde på formen) og koblingstabel `fact_stedform` (faktum → den navneform, bogen brugte). Ingen
kolonne på `fact` (dens bevidste regel om ingen ekstra kolonner). `relativ_henvisning` tilføjes til `place_type`;
relative ordlyde (»s.st.«) bliver aldrig navneformer.

**Visning.** Detaljen vises ved begivenheden i livsrejsen og på kortet (»Slesvig Domkirke (koret)«); kortpunktet
hedder kirken. Ikke i faktumlinjen (issue #687, efter oprydningen).

**Ny anon-læsning (begrundelse).** View `fact_steddetalje(fact_id, detalje)` med `security_invoker`, så `fact`'s
egen RLS afgør synligheden; kun detaljen er læsbar (tabel-SELECT tilbagekaldt, kolonne-grants). Kolonne-grants til anon/authenticated:
`place_navneform(id, detalje)` og `fact_stedform(fact_id, navneform_id)` — ugennemsigtige id'er, og kun rækker
for fakta, læseren kan se under `fact`'s egen RLS (politikkerne korrelerer mod `fact`); selve navneformen
(`navneform`), `place_id`, `oprindelse` og `opslag` er ikke udleveret. Detaljen hentes i bidder à 200
faktum-id'er som `geoDatoer`. Nødvendig, fordi læseren ellers mister bogens præcisering ved sammenlægningen.

**Tilføjelse 12/12 om detaljen (#602).** En umarkeret detalje står i **formens** ordlyd. Den kan vises ved et
faktum med anden kildetekst, når flyttewriteren kobler faktummet til en form med en bogdetalje via
`p_detalje = NULL`. En markeret detalje er redaktørens stedtekst. Den er godkendt til visning ved alle nuværende og
fremtidige synlige koblinger. Skjulte fakta giver stadig ingen række i `fact_steddetalje`. Redaktøren kan rette
eller fjerne en eksisterende detalje, og fjernelsen er også markeret.

**Kendte rester ved fortryd.** En ændring frem og tilbage til samme værdi (A→B→A) kan generelt passere
divergenstjekket. Det gælder også, hvis fortryd vil slette en række, der blev indsat som markeret og siden blev
rettet frem og tilbage (en INSERT-invers). Det er latent, da ingen writer indsætter
markerede rækker. Opslaget efter en nyere ændring kan tage længere tid uden indeks på `change_event(tabel,row_pk)`.
Det kører kun i den sjældne gren, hvor fortryd vil fjerne markeringen (`true` → `false`).

**Sammenlægning** omhænger kun versionerede referencer (`fact.sted_id`, `estate.sted_id`/`godssted_id`,
`place.parent_id`) og afviser steder med polymorfe henvisninger eller stedmærker; writeren overtager aldrig
koordinat eller QID. Fortryd afviser at genskabe henvisninger til slettede steder.

**Stedstrukturen skrives serielt.** Alle indgange, der opretter, omdøber, flytter, sammenlægger eller sletter steder
(inkl. kortets writere, fortryd og 7b's S9), tager `daa-fortryd-slet` → `daa-steder-struktur` (eksklusiv) → række-
låse. Det erstatter lokale låseordner og lukker dubletter fra samtidige oprettelser. Pris: stedændringer venter på
hinanden; med én redaktør uden betydning. **Kendt rest:** polymorfe henvisninger skrevet af andre writere samtidig
med en sammenlægning (som for enhver stedsletning i dag; løses med R37B-6).

**Fase 4** (kørsel af de 328 afgørelser) sker gennem en opløst, hash-bundet plan med stabile nøgler for nye steder,
låst genkontrol pr. klynge og eksakt kontrol af skrivesættet.

## BESLUTTET: tegn og lag på Slægtens kort — segl pr. sted, tallet er personer + godser (#652, 2026-12-10)

> Projektejeren 10/12: segl (udkast B), boks ved klik (valg A), tallet = personer + godser, mobil i eget issue (#688).
> Design `docs/superpowers/specs/2026-12-10-kort-spor4-tegn-og-lag-design.md`; web i PR #689.

- Al tælling og samling ligger i `samlKortSteder` (`@daa/core`), så web og mobil tæller ens. Samme person, slags og
  sted fra to udgaver tæller én gang; en vielse genkendes på parret, ikke på familierækken.
- Et sted er kun fyldt, når alle dets viste punkter er sikre (invariant 7); klynger er altid fyldte, fordi godser ofte
  låner sognets punkt, og næsten alle klynger ellers ville blive hule.
- Linjefiltret viser kun vielser, hvor en af parterne hører til linjen (før: alle vielser).
- Slukkede chips beholder deres tal: chipsene er også signaturforklaring.
- Godslisten åbner boksen, når flere godser deler sted; ét gods åbner direkte.
- Minikort og det forstørrede kort viser intet tal og ingen boks (en vielse ville ellers vise »2« på én persons kort).
- Seglene ligger i `@daa/map-style/tegn` uden grundkortet, fordi chipsene er i startbundtet; SVG'erne er i dobbelt
  opløsning og registreres med `pixelRatio: 2`.
- Udskudte småfund fra reviewene står i #691.

## BESLUTTET: L1b-planens ni punkter (7b, 2026-12-07)

> Projektejeren 7/12 valgte anbefalingen i alle ni punkter i
> [L1b-planen](superpowers/plans/2026-12-07-7b-l1b-rygrad.md) (måling på kopi 3 i planens indledning).

1. **Krydstjekket er et trin i kæden mellem S3 og S4**, ikke en ændring af `record_placement_plan` (i prod §89).
   Det præciserer posten nedenfor. Virkningen er den samme: en post, der fejler, placeres ikke og går på kort.
2. **Parkilden er børneklausulen i postteksten** (58 af 86 testet, 0 afvigere), med entydigt S3-navnematch som
   supplement. Placeringer uden par bliver placeret og mærket »utestet«, men får ingen forældrefamilie i L1b.
3. **Udskudte rækker gælder kun familieled** til en offentlig person. Fakta eller medlemskab på en offentlig person
   stopper importen (`UDSKUDT_IKKE_TILLADT`).
4. **Dødsgrundlaget følger spec'ens regel** (G14, E15). Det giver ca. 29 kort på de nye slægter.
5. **Klyngning i to led.** Led A samler hovedposterne før S5. Led B samler ægtefællerne efter relationspersonas.
   Det afviger fra spec'ens ordlyd, fordi relationspersonas kræver hovedpersonens accepterede identitet.
6. **Kerneforslag accepteres bundet til den godkendte S3-pakke** (`pakke-accept-v1` og pakkens sha). Det gælder navn,
   fødsel og død.
7. **Køn er en arbejdsværdi sat af reglen `koen-v1`.** Uenighed eller ingen kilde giver kort.
8. **Kildehenvisningen er label med side + promotionsbinding.** Bogtekst kopieres ikke ind i `citat_tekst`.
9. **Genkørsel efter fortrydelse genåbner samme import** (`fortrudt` → `forberedt`).

**Gennemsynspunkterne (a)-(d) (projektejeren 7/12):** (a)-(c) ja. Det betyder:
- accept af ægteskaber, der får en familie, og af ægtefællernes årstal;
- ændringer i prod-funktionerne `decide_source_persona_identity`, `relation_binding_state`,
  `validate_reimport_authorization_payload` og eventuelt `red_fortryd_change_set`;
- de fem unummererede får ingen placering, og deres slægt vælges på kort.

(d) »jeg synes ikke det er noget problem at posten bare bliver publiceret, hvis man kan. Ellers så vent til L2.« En
hovedpost, der er samme person som en offentlig prod-person, får sin tekst publiceret på den person ved aktiveringen
(planens Task 4b). Fakta, familier og medlemskab venter til L2. Task 4b bygges kun, hvis gate-målingen finder mindst
én sådan post.

**Reviewbudget overskredet med projektejerens tilladelse (7/12):** planen fik tre Codex-runder i stedet for to,
fordi rettelserne i runde 2 ikke var gennemgået. Runde 3's smallere fund er rettet som reglerne R1-R4 i planens bilag.
Der kommer ingen runde 4.

## BESLUTTET: Kobberstik med detaljer ved høj zoom og stilvalg i kortredaktøren (#602, 2026-12-07)

**Beslutning.** Læserens kobberstik viser serviceveje, gård- og bydelsnavne samt kirke- og
herregårdsnavne fra zoom 13 (navnene efter flisernes egen `min_zoom` og under bynavnene, så
landsbyens navn vinder), og bygninger med omrids samt stiplede markveje, stier og ridestier
fra zoom 14. Fortove og cykelstier tegnes ikke. Web og mobil bruger samme kortstil.

**Redaktion.** Detaljekortet har tydeligere farver, bygningsomrids og større tekst.
Redaktøren kan skifte til læserens kort og tilbage med nål, nabopunkter og søgering
bevaret. Stilvalget gemmes lokalt i browseren.

## BESLUTTET: mobilens årbogsfoto bygges af telefonens egne SVG-filtre, med reserve og en betingelse før drift (#665, 2026-12-07)

> Projektejeren 7/12: »ja, prøv 1b«, efter at have set eksempler på, hvor tæt hver vej kommer. PR #677.

- **Vej 1b:** react-native-svg 15.15.4 har hverken `feComponentTransfer` eller `feTurbulence` nativt. Webbens
  palettabel tilnærmes derfor med et tredjegradspolynomium pr. kanal, låst så hvid rammer papirfarven præcist. Det
  regnes ud med `FeColorMatrix` og to `FeComposite arithmetic`-produkter (`aarbogsfotoKaede` i `@daa/feed`).
  Afvigelse fra web i simulering og måling: ca. 2 trin i gennemsnit (af 255). Intet korn.
- **To sæt tal, fordi platformene regner forskelligt:** Android regner arithmetic i heltal 0–255 (`k1 = 1/255`), og
  iPhone regner i lineært lys gennem CoreImage. Begge er særheder ved den version af biblioteket.
- **Reserve:** er react-native-svg ikke 15.15.4, viser appen originalbillederne (`mobile/src/components/aarbogsfotoVersion.ts`);
  hellere uden tone end med forkerte farver. En jest-test fejler samtidig. Først når udviklerskærmen `/dev/aarbogsfoto`
  stemmer med facit på både Android og iPhone, rettes versionstallet.
- **Betingelse før mobilappen går i drift:** tonen flyttes til en løsning, der ikke afhænger af bibliotekets særheder:
  Skia (egen shader, præcis tone og korn, større app) eller færdigtonede varianter fra serveren (DDL på
  `media_variant.tier`, backfill og gengivelse ved hver paletændring). Valget tages, når driftsdatoen nærmer sig
  (kommentar i #665).
- **Fravalgt nu:** Skia og servervarianter (se ovenfor), samt en lineær farvematrix (vej 1a, 2–5 trin fra facit) og
  andengradskurven (op til 23 trin fra facit på iPhone).
- Billedfeltet måles, og filtret tegnes forfra ved hver ny størrelse, fordi react-native-svg ikke tegner et filter om,
  når Svg'en ændrer størrelse.

## BESLUTTET: L1b begynder med placeringens krydstjek og vejen for udskudte rækker (7b, 2026-12-07)

> Projektejeren 7/12: »håndter de to fund efter din anbefaling« (L1a's
> [kopibevis](superpowers/plans/7b-l1a/kopibevis.md)).

- **Fund 1 — udskudte rækker (S8) er mindst 1.** Mindst ét ægteskab har en modpart, der allerede er offentlig. Spec'ens
  stopregel gælder, og målingen kræver nu mekanismen: rækken forberedes i S8/S7 og skrives først ved aktiveringen (S11).
  Den bygges i L1b, før L1b skriver familier. Kandidatgeneratorens tiers kan ikke se modparter, der kun kendes ved navn
  (højst 0,6 mod grænsen 0,7). Udvælgelsen kan derfor ikke hvile på tiers alene og skal bevises med en positiv kontrol.
- **Fund 2 — placeringen mangler 5c-1's forælder-barn-krydstjek.** `private.record_placement_plan` ville placere de 11
  Reventlow-records (V-82..V-92), som 5c-1 med vilje lod stå `unresolved`. I L1b får placeringen krydstjekket (barn og
  forælder i samme linje står præcis ét slægtled fra hinanden) med en `unresolved`-udgang som i 5c-1. Krydstjekket
  kræver personaernes relationer, som først findes i L1b.
- **Rækkefølge i L1b:** (1) krydstjekket i placeringen; (2) de 93 nye placeringer måles med krydstjekket, før nogen
  familie skrives, og fejl bliver kort til projektejeren; (3) mekanismen for udskudte rækker; derefter resten af L1b
  efter spec'en §6.5.
- Reventlow berøres ikke: S4 placerer kun importens egne records. Kravet om at Reventlows preview svarer til dagens
  placeringer skal fortsat gælde, også for de 11 uplacerede.
- **Målt 7/12 (L1b PR 1, [krydstjek-maaling](superpowers/plans/7b-l1b/krydstjek-maaling.md)):** af de 93 placeringer
  er 60 testet og 33 utestet; 0 afviger, så intet kort. Reventlow-regressionen giver de 11 afvigere, alle blandt de
  uplacerede og 0 blandt de 580 placerede. Parkilden genfinder 251 af Reventlows kendte par med 0 forkerte.

## BESLUTTET: Kortredaktøren bruger detaljekort og stedsøgning via Nominatim (#602, 2026-12-07)

**Beslutning.** Redaktion → Steder bruger Protomaps-standardstilen `light` med DAA's egne
skrifter. Læserkortene beholder kobberstik-stilen. Redaktøren kan søge efter et sted via
OpenStreetMaps Nominatim. Et valgt resultat centrerer kortet og viser en ring. Redaktøren
placerer selv nålen.

**Afgrænsning.** Søgeopslaget er kun tilgængeligt fra redaktørfladen. Søgeteksten er det
eneste tekstfelt, der sendes. Opslaget kan desuden få et vejledende kortudsnit omkring
stedets midtpunkt. Der indføres ingen DB-ændring eller anon-grant. Vercels `connect-src`
tillader `https://nominatim.openstreetmap.org`.

**Drift.** Klienten søger ved Enter eller klik på Søg, sender højst ét kald pr. sekund
og viser »Søgning: © OpenStreetMap« ved resultaterne. Photon er fravalgt, fordi tjenesten
drives privat efter fair use-vilkår.

## BESLUTTET: gennemsigtige uploads gemmes som WebP; ingen særskilt mærkestørrelse (2026-12-07)

> Projektejeren 7/12. PR #670.

- Redaktørupload genkoder kilder, der kan være gennemsigtige (PNG, WebP, GIF; filendelsen afgør det, hvis mime-typen
  mangler), til **WebP**; alt andet til JPEG som før. Valgt frem for PNG, fordi WebP bevarer alfakanalen og stadig er
  komprimeret (våbnet: 68 KB som WebP mod 108 KB som JPEG i 1100 px). Web bruger blobbens faktiske type, så en browser
  uden WebP-kodning gemmer PNG i stedet for at fejle.
- **Ingen fjerde, mindre størrelse til slægtsmærket** (32-56 px, bruger thumb på 500 px). En 170 px-udgave ville spare
  ca. 16 KB én gang pr. session, men kræver DDL (`media_variant.tier` tillader kun `thumb`/`medium`) og ændrede
  writere. Tages op igen, hvis mærket kommer på mange flere sider eller slægter.

## BESLUTTET: slægtens og linjernes våben er koblinger, ikke filer eller rækkefølge (2026-12-07)

> Projektejeren 7/12. Design: `docs/superpowers/specs/2026-12-07-slaegtens-vaaben-design.md`; PR #660 (DB), #662 (redaktion), #663 (visning).

- Slægtens og hver linjes våben er en `relation` `slaegt|lineage →[vaaben]→ coat_of_arms`, højst én pr. ejer
  (udskudt exclusion constraint). Redaktøren indstiller den i web-redaktionen (»Våben for«, `red_saet_vaaben`).
  Ingen FK-kolonner på `slaegt`/`lineage` (invariant 2) og ingen valg efter id-orden (`arms[0]`) nogen steder.
- Et våben må deles: samme våben kan være slægtens og en eller flere linjers.
- Det brune mærke er et flag `kvalifikator.maerke` på billedets `afbildet`-kobling, højst ét pr. våben
  (`red_saet_vaabenmaerke`). Mangler mærket, bruges farvebilledet. Mærket vises aldrig i »Øvrige gengivelser« eller i
  bogens galleri. **Ét billede kan være begge dele** (projektejeren 7/12, efter #666): web tegner det lille mærke gennem
  årbogsfiltret (`AarbogsfotoFilter`, uden korn), så har et våben kun sit eget mærke, er det også farvebilledet. Et
  billede, der er mærke for et *andet* våben, bliver aldrig farvebillede. Mobilen viser mærket i farver, til filtret
  kommer dér (#665).
- Web og mobil vælger gennem `vaabenOversigt` i `packages/core`; filerne fra #654/#657 udgår. Uden kobling vises
  monogrammet (og pladsholderen på Våben-siden).
- Slægtens våbenpost er oprettet uden blasonering/note; der er ingen tekst-writer endnu. Mobil-redaktion: #661.

## BESLUTTET: kortets periodefilter — årstal på alle punkter, dæmpning af dem uden årstal (2026-12-07)

> Projektejeren 6/12, valg A; design `docs/superpowers/specs/2026-12-06-kort-periodefilter-design.md`. Rest af spor 4 i #652.

- Et punkt er *inde*, når et af dets årsspænd overlapper perioden. Et spænd uden begge ender er intet spænd. Et punkt
  helt uden årstal, eller et gods hvor et synligt ejerskab mangler årstal, er *uden årstal* og tegnes dæmpet frem for at
  forsvinde: det er en usikkerhed, ikke en afvisning (invariant 7).
- Ukendt start eller slutning på et ejerskab bliver ejerens fødsels- eller dødsår (yderrammer, omtrentlig); »senest
  1490« bruges kun, når fødselsåret mangler. Fravalgt: at bruge »senest«-året som start (skjulte godset i ejerens
  tidlige år).
- Dæmpede punkter ligger i en egen, uklyngede kilde under de øvrige, så klyngernes tal kun tæller punkter i perioden.
- Ingen nye tabeller, kolonner eller grants: datoerne hentes som gæst fra `conclusion`/`assertion` i bidder à 200
  (samtidige), ejerperioderne fra `relation.ejerperiode_*`. Mobilen henter ejerperioderne først, når kortet åbnes,
  ikke i opstartens relationskald: en afvist kolonne dér ville have tømt embeder og ejere, og svaret voksede 370 KB
  (Codex-review #658).
- Kendte rester: ~160 ejerskaber med én åben ende vises i alle perioder i den retning; »s.å.« opløses mod den
  sammenfoldede persons livsdato; webkortet zoomer til punkterne ved periodeskift.

## BESLUTTET: feedets billeder vises som trykte årbogsfotos, lightboxen i originalfarver (2026-12-07)

> Projektejeren 7/12, PR #666 (web). Mobil: PR #677 (se mobilbeslutningen ovenfor).

- **Alle** billeder i webfeedets billedstribe får tonen »Årbogsfoto«, også våben. Først var våben undtaget, fordi
  tinkturerne bærer betydning. Projektejeren valgte samme dag et samlet udtryk i feedet. Tinkturerne ses i lightboxen,
  som altid viser originalen.
- Kun feedet. Personside, våbenside og biografiens billeder er urørte. Undtagelse: slægtens små mærker bruger samme
  filter med eget id og uden korn (se våbenbeslutningen ovenfor).
- **Teknik:** ét inline SVG-filter pr. side (`web/src/components/feed/AarbogsfotoFilter.tsx`):
  - lysheden får et trykkorn (`feTurbulence`) og mappes derefter gennem en palettabel (`feComponentTransfer`);
  - paletten og kornet beregnes i `@daa/feed` (`packages/feed/src/aarbogsfoto.ts`), så mobil kan bruge de samme tal.
- **Fravalgt:**
  - forhåndsrenderede billedvarianter (kræver lager og en behandlingsrute i prod);
  - canvas i browseren (kræver CORS på Supabase Storage);
  - CSS `sepia()`/`grayscale()` (rammer ikke paletten og giver intet korn).
- **Tonen er fundet i billedlaboratoriet** (`labs/historisk-billede`, gren `feat/billedlab-historisk`): standardpaletten
  ink → inkMuted → inkMutedOnInverse → papir, brun tone 0,4, kontrast 0,1, gamma 0,9 og korn 0,35. Ændres forvalget
  dér, skal `AARBOGSFOTO` i `@daa/feed` følge med.
- **Kobling:** striben bruger `url(#daa-aarbogsfoto)`. Genbruges `FeedMediaStrip` uden for feedet, skal filtret
  monteres dér, ellers kan billederne forsvinde.

## BESLUTTET: kortredaktøren (#602), del A: databasen (2026-12-07)

> Spec `docs/superpowers/specs/2026-12-07-kortredaktoer-602-design.md`. Blokken `kortredaktoer-602` står sidst i
> `db-migrations.sql`; ingen ny tabel, kolonne eller anon-grant.

- **Egen operation `kortredaktoer` og en fast regel for kilden (2026-12-07).** Writerne `red_placer_sted` og
  `red_placer_gods` skriver kun gennem spor 2's kerne, i ét ændringssæt med operationen `kortredaktoer`. Flyttes et punkt
  mere end 1e-6 grader (bredde eller længde), eller havde stedet intet punkt, bliver kilden `redaktoer`. Flyttes det
  ikke (fx fordi kortet kun har afrundet), beholdes den gamle kilde og de gamle koordinater, og kun sikkerheden ændres:
  en afrunding må ikke gøre et Wikidata-punkt til et redaktørpunkt.
- **`p_fjern_qid` er eneste vej til at fjerne et forkert Wikidata-ID.** QID bevares ved enhver placering og ved fjernelse
  af punktet; kun et eksplicit `p_fjern_qid` nulstiller det, og ændringssættets tekst nævner det. Så et forkert ID kan
  rettes, men aldrig forsvinde som en bivirkning af en flytning.
- **Slettevagten gælder alle sletninger af steder, ikke kun godsstedets fortrydelse.** Constraint-triggeren
  `trg_place_slet_i_brug` (udskudt til commit) afviser at slette et sted, der stadig er i brug (`PLACE_I_BRUG`), uanset
  hvem der sletter. Det beskytter en fortrydelse af `red_placer_gods`, når andre skriv har henvist til det nye godssted
  siden. Henvisninger, der slettes i samme transaktion (barnesteder, fakta), tæller ikke. Triggeren oprettes betinget
  (ikke `DROP TRIGGER`), så en gentagen kørsel ikke tager `ACCESS EXCLUSIVE` på `place` og blokerer kortlæserne.
- **`red_kortredaktoer_liste` er kun for `authenticated` (ingen anon).** Listen rummer arbejdslisten med brugstal og
  7b-låse og er redaktørens værktøj; kortets offentlige læsning går uændret gennem de eksisterende anon-flader.
  Funktionen kræver `current_rolle() = 'redaktion'` og står på den faste liste over klientkaldbare funktioner (`red_*`).
- **Kendt rest løftes:** `red_sammenlaeg_estate` tager ikke `godssted_id` med, og det løses i #602 del B (se
  kortvisningens spor 2 nedenfor).

## BESLUTTET (foreløbig): forsidens søgeboks i rosenbrun uden for designsystemet (2026-12-06)

> Projektejeren 6/12, PR #647.

- Søgeboksen øverst på webforsiden har baggrunden `#e8d5cf` (dæmpet rosenbrun) med bordeaux-kant. Farven står som
  konstanten `SOEGEBOKS_ROSENBRUN` i `web/src/components/HomeView.tsx`, ikke som et token, fordi
  `packages/theme/src/tokens.json` er en uændret kopi af designsystemet i Claude Design.
- Fravalgt efter skærmbilleder: designsystemets mørke flade (for sort), den mørkere beige `surfaceSunken` (for bleg),
  fuld bordeaux (for dominerende) og en ren rosa uden beige (blandet med hvidt).
- Bliver farven permanent, skal den ind i Claude Design først og derfra kopieres til `packages/theme`.

## BESLUTTET: webfeedet får uendelig rulning og murværk (2026-12-06)

> Projektejeren 6/12. Afløser webvalget om knappen »Vend flere« fra 12/11 og samme princip i
> linje 97 i [webredesignets overdragelse](design/2026-11-12-webredesign-overdragelse.md).

- Hovedsiden og slægtens forside viser 12 blade pr. uddeling. Næste uddeling kommer automatisk nær bunden.
  Reserveknappen »Vis flere blade« giver tastaturbrugere adgang til næste uddeling og flytter fokus til dens første blad.
- Murværket har op til to spalter (ca. 517 px brede blade ved fuld bredde, én spalte under ca. 700 px), så
  teksten får en behagelig linjelængde. Hvert nyt blad lægges i den korteste spalte. Stående blade beholder deres spalte, så længe spalteantallet
  er det samme. En højdeændring flytter kun bladene nedenunder i samme spalte.
- Den blokvise spaltevisning efterlod huller under de korteste spalter. Projektejeren ønsker rulning som i Threads,
  Instagram og Aarbogens mobilapp.

## BESLUTTET: mobilappens navigation — kun for medlemmer, fem faner, kun Slægterne har en valgt slægt (2026-12-05)

> Projektejeren 4-5/12. Design: `docs/superpowers/specs/2026-12-04-mobil-navigation-design.md` (PR #634);
> overdragelse: `docs/design/2026-12-05-mobil-navigation-overdragelse.md`.

- **Appen er kun for medlemmer og abonnenter.** Navigationen antager, at brugeren er logget ind. Logget ind ≠ må se
  levende (invariant 8). *Hvorfor:* appen er ledsageren for medlemmer; web er opslagsværket.
- **Faner: Hjem · Slægterne · Dit stamtræ · Kort · Søg.** Min side flytter til venstremenuen; Slægtskab bor i Dit
  stamtræ. **Kun Slægterne har en valgt slægt;** de andre faner starter altid samme sted. *Hvorfor:* en skjult,
  fælles »valgt slægt« gav forsiden DAA's logo med navnet Reventlow.
- **Et tryk på Slægterne åbner altid et ark nedefra** oven på den aktuelle skærm (ikke en side, ikke »sidst valgte«).
- **Kort-fanen er »her hvor jeg står«** (genoptager formål B fra kortdesignet 2/12); slægtens kort bor på slægtens side.
- **Ingen store mørke flader på mobilen:** fremhævede kort er `surface-sunken` med kant, ikke `surface-inverse` som på
  web. *Hvorfor:* projektejeren fandt sort og bordeaux for dominerende. Ret ikke mobilen tilbage til web.
- **Dele, der læser på tværs af slægter, venter på #622 punkt 1** og bygges gennem et dataadgangslag, ikke direkte mod
  `useStore().model`.
- **Undtagelse, kortet (projektejeren 5/12):** fase 6 (kortet i fuld skærm, søgning og piller) bygges nu bag
  `useKortData()` på helmodellen, så skærmene ikke læser `model` direkte. Periodefilteret venter på kort spor 4.
  Design: `docs/superpowers/specs/2026-12-05-mobil-kort-design.md`.
- **Kortets regler fra telefontesten (projektejeren 5/12):** linjefilteret viser kun godser med en synlig ejer fra
  linjen og forklarer det under pillerne; egen position er blæk med guldring (ikke blå, ikke stedernes bordeaux);
  ← går altid direkte tilbage som på iPhone, mens Androids tilbage-knap rydder lag for lag; arkets liste scroller i
  halv og fuld højde.
- **Ingen Dagens blad på forsiden (projektejeren 6/12, #645):** mobilen slår »dagens person« fra med samme liste som
  web (`TEMP_DISABLED_KINDS`). Sæt det ikke ind igen uden et ønske.

## BESLUTTET: hastighedsarbejdet i POC'en stopper; forside-filen hentes færdig i baggrunden; plan før produktion i #622 (#607, #422, 2026-12-03)

> Projektejeren 3/12: »vi stopper her med POC« (efter #608, #613, #615, #618 og #619). Spørgsmålet om produktion
> er samlet i #622.

- **Forside-filen (afløser »Tilbagefald« og »Rutine før fremvisning« i afgørelsen 2026-11-24 nedenfor):** browseren
  lader hentningen af `/api/forside-data` køre færdig i baggrunden, selv om forsiden går videre efter 2 s, og bruger
  filen, hvis den kommer, før browserens egen hentning er færdig (#608). *Hvorfor:* et afbrudt kald fylder ikke Vercels
  CDN-cache (målt 3/12), så filen blev aldrig gemt efter en deploy. Hentningen starter i `main.tsx` på forsiden og
  slægtens side, ikke på andre sider. *Fravalgt:* opvarmning fra GitHub Actions — Vercel gemmer pr. region, og danske
  besøgende rammer `arn1`, mens Actions kører i USA. *Kendt rest:* den første besøgende efter en deploy bygger stadig
  filen (~7 s), og samtidige besøg bygger hver deres (Vercel samler dem ikke); et job, der bygger filen, er #622 pkt 3.
- **Forside-filtret (#613):** biografier og livsdatoer hentes kun for personer, der kan opfylde forsidekravet (navn,
  voksen, død for mindst 25 år siden — med et års margen); hele samme_som-gruppen tages med, hvis ét medlem består, og
  kan grupperne ikke hentes, tages alle med. Browseren og serveren bruger samme datoregel og samme krav (delt kode, ikke
  en kopi i SQL).
- **Personsidens cache (#615, #618):** detaljer huskes i 5 minutter pr. sideindlæsning (højst 30 personer), og
  kontraktversionen hentes én gang pr. sideindlæsning. Cachen og forhåndshentningen venter, til sessionen er slået op,
  og glemmes ved brugerskift — ellers kunne en redaktørs svar blive vist for en gæst. For en redaktør fornyes en gemt
  detalje over 10 s gammel i baggrunden (en rettelse i en anden fane ses). Biografier hentes i bidder à 100 med 2
  samtidige kald (målt bedst efter #422 vej 1).
- **Hvorfor stoppe:** personsiden er ~1,5 s for en gæst; tre kæder (koordinat-kaldet, relationer → konklusioner,
  familiemedlemmer side for side) slutter inden for ~0,2 s af hinanden, så ingen enkelt rettelse giver mere end
  ~0,1 s. Næste skridt er en ombygning (hver side henter kun sine egne data), og den hører til produktion, ikke POC'en.

## BESLUTTET: børn, som importen parkerede hos faderen alene, flyttes til det ægteskab, bogen nævner (#609, 2026-12-03)

> Projektejeren 3/12: børnerækkefølgen flyttes til #604; de tømte familier (kun faderen) bliver stående.
> Kontrolleret afbrydelse af 7b (roadmap, B13): grund = 1939-data, som læserne ser forkert (børn uden mor, selv om
> bogen nævner hende); slut = kørslen i prod; retur = 7b L1a.

- **Årsag:** `load_daa.R` (frosset) parkerer bevidst børn på en union med kun forælderen, når forælderen har to
  eller flere ægteskaber, og barnets `aegteskab_kontekst` ikke kunne matches (review 11: ingen tavse fejl-links).
  Det ramte 4 familier i 1939 (732-735). De 8 andre familier med én part og børn (alle kilde 1) er ikke
  parkeringer: forælderen har ingen andre ægteskaber, så den anden forælder er blot ukendt.
- **Flyttes (bogen siger ægteskabet, PDF-side 594-595):** 1441 Henrik og 1442 Ove Tagesen → 673 (Elsif
  Kerkendorp), 1443 Knud Joachimsen → 676 (Alhed Moltke), 1444 Ingeborg → 677 (Cathrine Frille), 1453 Anders
  Jakobsen og 1454 Agathe → 686 (Anne Flemming). **Bliver:** Ove Tagesens børn (734): bogen nævner ikke ægteskabet.
- **Vejen:** `red_tilfoej_foraeldre_paastand` (kilde 3, side, bogens ordlyd) → konflikt med importens påstand;
  `red_vaelg_foraeldre` vælger den nye og flytter barnet (`red_flyt_barn`); `red_set_familie_konfidens(…, NULL)`
  nulstiller den »omstridt«, som `red_flyt_barn` tager med fra den gamle række, så barnet står som søskendene.
  Importens påstand bevares som ikke-valgt (invariant 1); slottet står derfor i redaktionens »Forældre-konflikter«
  som afklaret, som 73 andre.
- **De tømte familier 732, 733 og 735** bliver stående med kun faderen. Læseren viser dem ikke (en union uden anden
  part og uden børn giver hverken ægtefælle eller børnegruppe), importens påstande peger på dem, og der findes ingen
  skrivevej, der sletter en familie.
- **Børnerækkefølgen er ikke med (→ #604):** læseren bruger legacy-koordinater for hele kilde 3 (565 af 565 rækker),
  fordi kildegaten i `public_person_source_coordinates` falder, når to placements deler (entry, slægtled, kuld, nr.).
  Det gør præcis ét par: 934 Henrik og 935 Claus (Stamme-holstenske, 3. slægtled, uden nummer). Døtrene fra #536 har
  bogens placering (fx Kirsten VI 4), men den bruges ikke. At rette parret skifter hele 1939 til placement på én gang.
- **Kørslen:** `docs/runbooks/2026-12-03-boern-rette-aegteskab-609.sql`, ét ændringssæt pr. barn (summary
  »609: …«), fortrydes med `red_fortryd_change_set`. Wrapper `tools/609-boern-rette-aegteskab/609.zsh`. I prod som
  §85.

## BESLUTTET: slægtskabsord — korte ord så langt de er almindelige, derefter en beskrivelse gennem den fælles ane (#444, 2026-12-03)

> Projektejeren 3/12: søskende til en fjern ane stod som »grandtante«, og »1. grads fætter · 6 gange forskudt« var
> svært at forstå. Svar på de fire spørgsmål: 1) efter tiptipoldefar kommer 3×tipoldefar, 4×tipoldefar …;
> grandonkel er fint; 2) halvfætter; 3) beskrivelse gennem fælles ane; 4) »forskudt« udgår.

- **Direkte linje:** far, bedstefar, oldefar, tipoldefar, tiptipoldefar, derefter 3×tipoldefar, 4×tipoldefar …
  (og tilsvarende barnebarn … tiptipoldebarn, 3×tipoldebarn). Gælder både »Er vi i familie?« og personsiden.
- **Søskende til en ane / søskendes efterkommere:** onkel/tante og grandonkel/grandtante (nevø/niece,
  grandnevø/grandniece). Længere ude: »søster til din 4×tipoldefar«, »oldebarn af din bror«.
- **Fætre:** fætter/kusine; næstsøskendebørn hedder halvfætter/halvkusine. Længere ude og ved forskydning beskrives
  slægtskabet gennem den fælles anes to børn: »din bedstefar og hendes oldemor var bror og søster«. »N. grads« og
  »forskudt« bruges ikke.
- **Halv:** kun på søskende (halvbror, halvsøster, også i beskrivelserne). På onkel/fætter-ord står »· gennem
  halvsøskende«, fordi »halvfætter« på dansk betyder næstsøskendebarn.
- **Ét sted:** reglerne bor i `packages/core/src/relationship.ts` (`relationshipLabel` til parret,
  `slaegtskabTilMig` til personsiden), så web og mobil siger det samme. I parret er A »den første« og B »den anden«,
  som i »Er vi i familie?«. Sammenlægning af veje i samme afstand grupperer beskrivelser på afstanden, ikke ordlyden
  (anernes køn indgår i ordlyden), og skriver »Dobbelt slægtskab: …« foran.

## BESLUTTET: 1939-døtre uden barn-kobling får en kildebundet forældre-påstand (#536, 2026-12-03)

> Projektejeren 3/12: »kun 6 sikre«, Hedevig Maria med, Holck i samme kørsel; flytningerne i #609. Kontrolleret
> afbrydelse af 7b (roadmap, B13): grund = 1939-data, som læserne ser forkert (gifte døtre uden forældre);
> slut = kørslen i prod; retur = 7b L1a.

- **Vejen:** `red_tilfoej_foraeldre_paastand` (kilde 3, PDF-siden hvor bogens linje står, bogens ordlyd som citat)
  og derefter `red_vaelg_foraeldre`. Ikke `red_tilfoej_barn` alene: den skriver en forældre-påstand »(kilde mangler)«,
  mens søskendene har kildebundne påstande (kilde 3, primær). Der er ingen åbne `relation.child`-fortolkninger for
  personerne (de 4 `proposed` i kilde 3 er andre poster), så fortolkningskæden har intet at fremme.
- **De seks:** 1797 Anna → 672, 1798 Kirsten og 1799 Margrethe → 682, 1801 Magdalene → 692, 1800 Mette → 687
  (2. ægteskab) og 947 Hedevig Maria → 385. De fynske døtre har allerede placement og linjemedlemskab som søstrene;
  kun familiekoblingen manglede. 947 står i bogens afsnit »kan ikke anvises Plads« og får forældre, men ingen linje.
- **OCR:** 1828 »Henrik Hoick« → »Henrik Holck« med `red_ret_ocr_paastand` (personen har intet importanker, så
  `red_ret_ocr_felt` kan ikke bruges).
- **Ingen handling (data svarer til bogen):** 950 Anna Sophie (faderen »Wolf R. † 1735« er ingen person i bogen),
  951 Engelke (ingen forældre nævnt; kun navnespørgsmålet står åbent), 1549 Anna Catharine Reventlow (bogen skriver
  netop det, s. 0030; von Both er Lorenz' hustru på en anden linje), 1437/1740 (stamfar, ingen forældre i bogen) og
  748 Hartvig ⚭ Abel (korrekt par fra PAGE 0011-12; Hartvig »angives at være Søn af Hr. Henrik«, ikke koblet).
- **Kørslen:** `docs/runbooks/2026-12-03-barn-koblinger-536.sql`, ét ændringssæt pr. person (summary »536: …«),
  fortrydes med `red_fortryd_change_set`. Wrapper `tools/536-barn-koblinger/536.zsh`. I prod som §83.

## BESLUTTET: bløde orddelinger rettes i data kun ad de eksisterende skriveveje; A2-låsen brydes ikke (#600, 2026-12-03)

> Projektejeren 3/12: »Delvis nu« (af: smal A2-undtagelse nu / delvis nu / udskyd alt). Kørt som §82.

- **Rettet nu:** det, de almindelige redaktørskrivere kan uden DDL: de 2 publicerede tekster uden hændelser, de 2
  kladder og navnet på person 1819 (OCR-rettelse). Ny tekst = `rensOrddeling(gammel)`, samme regel som visningen.
- **Ikke nu:** de 14 tekster med hændelser. Tekstrevision under hændelser afvises (review 37 A2), og en rå `UPDATE`
  ville gøre de publicerede tekster forældede (`revalidate` afviser tekstdrift). Kandidat til senere: en smal undtagelse
  fra A2, der kun tillader revisionen, når ny tekst = `rensOrddeling(gammel)`, og som flytter `span_start`/`klausul`/
  `noegle` i samme transaktion. Det kræver sin egen beslutning her. Slægtsintroen 592 (ingen record-binding) venter
  også.
- **Røres ikke:** kildeobservationer og andre evidensrækker (uforanderlige) samt citaterne (alle har en kilde, så appen
  viser kildenavnet, ikke citatteksten).

## BESLUTTET: årstalsreglen holder ikke Walstorps og Muggeles poster tilbage fra modellen (7b L1a, 2026-12-04)

> Projektejeren 4/12: »Alle i familierne muggele og walstorp er døde en gang i 15. århundrede.«

- **Eligibility v2 (`exclusion-2018-20-v2`) har reglen `tekstaar_over_doedsgraense`:** et årstal i postens tekst over
  dødsgrænsen (default 1906) holder posten væk fra modellen, fail-closed. På s. 370-384 ramte den 9 af 73 poster
  (årstal 1930-2017), som alle er senere henvisninger, ikke tegn på levende personer.
- **Reglen styres af profilen** (`rendition_metadata.tekstaar_regel`). De to r2-kildeevidensprofiler og de to tilhørende forslagsprofiler
  slår den fra med begrundelse og henvisning hertil. Mangler objektet, gælder 1906, og reglen er aktiv. Andre importer skal altså træffe
  deres egen afgørelse. Profiler, der ikke har taget stilling, beholder altså 1906 aktiv.
- **Tre former, ellers afvises profilen:** `{"doedsgraense": n}` (højst 1906), `{"doedsgraense": n, "begrundelse",
  "afgjort"}` (en grænse over 1906 kræver begge) og `{"aktiv": false, "begrundelse", "afgjort"}`. Begrundelse og afgørelse
  af blanktegn (også NBSP og nul-bredde-tegn) tæller som tomme, ens i Python og R. En høj grænse som 2100 uden afgørelse
  var ellers en skjult slå-fra-knap.
- **Én kilde til afgørelsen: writerprofilen.** Ledgeren binder profilens id og sha256 (`writer_profile_id`,
  `writer_profile_sha256`), og kørslen (`run_evidence_43b.py --writer-profile`) henter reglen fra netop den profilfil;
  en anden profil giver `LEDGER_WRITER_PROFIL_MISMATCH`. Profilen kan kun slå reglen fra for importens egne records
  (`import_record`, pr. række i ledgeren): alle andre records i kilden (fx en med en person fra en tidligere kørsel)
  udelukkes stadig på et årstal over 1906.
- **Afgørelsen gælder kildeprofilen som helhed.** Begrundelsen er fælles for profilens materiale og afgøres ikke
  for hver importpost. Materialet er publiceret, og alle personer i de tre slægtsafsnit er døde. Ved eksport afgør
  `import_record` fortsat, hvilke rækker der er omfattet af profilens undtagelse. Det bredere spørgsmål om
  nulevende personer står åbent i #630.
- **Reglen er frosset i renditionens identitet** (`ensure_reimport_source_evidence`, `REIMPORT_WRITER_RENDITION_DRIFT`):
  en senere ændring af `tekstaar_regel` ændrer profilens sha256 og giver drift ved genkørsel af writeren. Ændres
  reglen, skal det ske med en ny profilversion og en ny ledger, ikke ved at redigere profilen.
- **Records uden person frikendes kun, hvis de er importens egne** (oprettet af den kørsel, der forankrede dem i
  r2-renditionen; `import_record`). **Restrisiko, som ikke kan lukkes i dag:** en tidligere `person_external_id` kan
  ikke spores pålideligt. `red_slet_person` sletter rækken uden spor på recorden, `change_event` husker den kun ved en
  almindelig sletning, og `red_slet_person_helt` (som kræves for levende og private personer, netop dem der er farlige)
  fjerner også historikken. Er en importrecord, der senere har fået en person, og personen siden er slettet helt, kan
  den derfor ligne importens egen igen og blive eligible. Afbødning: eksporten kræver det forventede antal personløse
  importrecords (`--forventet-uden-person`) og stopper ved en afvigelse. Optællingen omfatter begge helpost-arter
  i hver ledger. I 7b L1a er tallet 104 (101 `person_post` og 3 `slaegt_tekst`). Ordlyden »en slettet persons record er
  udelukket« gælder kun records fra en tidligere kørsel eller en anden rendition, ikke denne sti.
- Spørgsmålet om nulevende personer og sprogmodeller (invariant 8, præsenslister) er ikke afgjort her, se #630.

## BESLUTTET: 7b L1a — placering som ny writer, valgregel for modelkørsler og S3 til forslag (2026-12-03)

Revenfeld (DAA 2018-20 s. 404-412, 25 nummererede og 3 unummererede poster) importeres i samme import som
Walstorp og Muggele (projektejeren 2026-12-05), så L1b-L5 deles; årstalsundtagelsen gælder også Revenfeld.
En slægt med kun én linje og uden trykt linjenummer (Revenfeld) får en teknisk linje med slægtens navn, fordi strukturwriteren kræver en linje under roden; appen viser ikke linjeniveauet for en sådan slægt (bygges i L4, web og mobil). Muggele beholder linjen »VIII«, fordi nummeret er trykt (projektejeren 2026-12-05).

> Projektejeren 3/12 under L1a-planen (`docs/superpowers/plans/2026-12-03-7b-l1a-evidens.md`).

- **S4 er en ny writer; `placement_ceremoni.sql` røres ikke.** Ceremonien virker på hele kilden og har sin egen
  COMMIT. Writeren placerer kun importens records under importen. Spec'ens »tør kørsel på Reventlow giver dagens
  resultat« bevises ved, at writerens forhåndsvisning af Reventlows records på en prod-kopi er lig de nuværende
  placeringer. Afvigelse fra spec'ens ordlyd (»generaliseres«), samme bevis.
- **Valgregel for S3:** hver post køres to gange med `gpt-5.6-terra`. Er svarene enige om indholdet, gælder det
  første; ellers kører `gpt-5.6-sol` posten, og dens svar gælder uden kort. Fastlagt før første kørsel (erfaring fra
  6c-3).

  Ændret 2026-12-05 (projektejeren): gpt-6.1-terra (to kørsler) og gpt-6.2-sol (afgør); 5.6 er forældet, og intet var kørt endnu. Task 13 rapporterer enighedsraten mellem de to Terra-kørsler.
- **S3 stopper ved forslag i L1a;** kort for uenighed mellem model og regel bygges i L2.
- **Afvisningsregel v2 (projektejeren 2026-12-06).** Claims med ukendt prædikat frasorteres og tælles, og de
  gyldige claims bruges. `mention.organization` udgjorde 5/68 claims i den første post i kopikørslen og 4/69
  claims på 9 poster i 6c-3, hvor 7/69 afviste claims blev accepteret. `PRINCIPAL_UDEN_PERSONA` og `ROLE_UNKNOWN`
  stopper fortsat. Kopibeviset viser antallet pr. post og i alt.
- **Afvisningsregel v3 (projektejeren 2026-12-06).** Alle 44 frasorterede claims i 26 cachede svar brugte
  `mention.organization`. Kendte stavevarianter læses som det gyldige prædikat og tælles særskilt.
  Tabellen ligger i forslagsprofilen. Næste promptversion skal nævne `mention.organisation` ved navn.
  Prompt 1.2.0 genbruges her, fordi en ændring ville ugyldiggøre cachen.
  I kopibevisets cache havde 44 af 44 `mention.organization`-claims en værdiform, som `mention.organisation` godtager, og 0 svar bestod udelukkende af disse claims, så den kendte rest ramte ingen svar og ville ellers stoppe synligt.
- **Unummererede poster (projektejeren 2026-12-05).** De to poster efter slutlinjen på s. 409 får S1-records,
  personaer og S3-eligibility ligesom de øvrige unummererede poster. De går til kort i L2 uden automatisk placering.
- **Samlet godkendelse (projektejeren 2026-12-05).** L1a's gennemsyns- og placeringsafgørelser er maskinelle
  »ja«. Projektejeren godkender `pakke.json` og `s3-pakke.json` hver især som helhed ved pakkens kanoniske sha
  i Task 13. Indholdsuenigheder håndteres i L2.
- S3 skrives gennem importens batchvej (projektejeren 2026-12-05), så forslagene står på skrivelisten; den ordinære
  vej under en åben import afvises af efterkontrollen.
- **Køn udtrækkes ikke af modellen** (som prompt 1.1.0 for Reventlow). L1b sætter `person.koen` efter spec'ens regel
  (søn/datter, ægteskabets modpart, titelord); uafklaret → kort. Bliver det mange kort, kan en lille målrettet
  modelkørsel på netop de poster komme senere.
- **Fødenavn får sit eget prædikat** (det syvende nye i PR 2's blok) i stedet for `person.name_variant`, så L2's
  promotionsregel bliver en direkte oversættelse til faktatypen `fødenavn` (#401), som appen viser. En navnevariant
  dækker også stavemåder og andre navneformer og ville kræve, at reglen gætter ud fra »f.« i citatet.
- **Overskrifter, segmenteringen ikke kan læse (Task 9):** grammatikken lærer gruppeindledningen og »af første eller
  andet ægteskab:« som profilnøgler; ukendte former stopper stadig tørkørslen.
- **Fund (backlog, latent, ikke rettet):** `private.reimport_canonical_json_text` sorterer nøgler med `ORDER BY 1` uden
  `COLLATE "C"`, så samme indhold *kan* give forskellig sha på baser med forskellig kollation, når nøgler som `B`/`a`
  forekommer. Det er ikke observeret: den forskel i TOTAL mellem CI og lokalt, der fik mistanken frem, skyldtes, at to
  versioner af kontrolværktøjet blev sammenlignet (rettet 3/12 efter L1a Task 1's diagnose). Gemte hashes afhænger af
  funktionen, så den ændres ikke; L1a's kontrolværktøj kanoniserer selv med `COLLATE "C"` som hærdning.
- **Overskridelse af reviewloftet (2026-12-01 pkt. 4, B13):** én smal Codex-runde ud over PR 1's 1+1, kun på
  rettelsen af runde 2's to fund i `source_text_revision`'s projektioner (evidens og kvitteringens parter/personas),
  lavet på PR 2-grenen. Grund: fund 2 var falsk grønt, og udskydelsen til PR 3 skyldtes loftet, ikke sagen.

### Afgørelser 2026-12-04 (Task 11/11b)

- L1a placerer 68 af de 73 poster. De fem unummererede poster placeres ikke automatisk i L1a og bliver kort i L2.
- Task 11b producerer forhåndsvisningen i `build_creation_preview.py`.
- De godkendte linjenavne er »VI. Den holstenske linje.«, »VII. Den danske linje.« og »VIII. linje«.
  Den godkendte skemabetegnelse er »Stamtavle, DAA 2018-20«.
- En placering kræver samme starttegn, eksklusive slutposition og tekst i postfilen, kildeevidensen og
  segmenteringen. Postfilens `linjer` ignoreres, fordi de tælles i et andet linjerum.
- Enhver ulæst overskrift sætter både linje og slægtled i tvivl. En læst linjeoverskrift ophæver tvivlen
  om både linje og slægtled. En læst slægtledsoverskrift ophæver tvivlen om slægtled.
- Tørkørslens prøve ruller transaktionen tilbage, så ingen rækker bevares. Identity-sekvenser kan rykke frem
  og efterlade huller i id'erne. Det er accepteret og svarer til runnerens eksisterende `--dry-run`.

## BESLUTTET: stedernes koordinater kommer fra Wikidata med proveniens, og godset får sit sted i estate.godssted_id (kort spor 2, 2026-12-03)

> Projektejeren 2-3/12 (brainstorm og efter dual review). Spec: `docs/superpowers/specs/2026-12-03-kort-spor2-wikidata-design.md`
> (A, B, G). Blok `kort-spor2-koordinater`; verify-enhed af samme navn.

- **Wikidata (CC0) er koordinatkilden**, ikke TNG (afløser designet 2/12's TNG-spor og #131). Koordinaten er en
  arbejdsværdi på stedet, ikke en påstand: `place.koord_kilde` (`wikidata`, `redaktoer`, `tng`, `ukendt`),
  `place.wikidata_qid` (`Q` + tal) og `place.koord_sikkerhed`. De 3 eksisterende koordinater får `ukendt`/`sikker` i
  blokken. Koordinat og proveniens er én enhed: kernen (`private.saet_stedkoordinat`) skriver lat, lon og alle tre i
  samme UPDATE, og en CHECK kræver kilde og sikkerhed, når lat er sat. Så kan fortryd aldrig genskabe en koordinat under
  en anden proveniens.
- **`sikker` / `omtrentlig`:** identiteten er sikker i begge; `sikker` = punktet er selve stedet, `omtrentlig` = punktet er
  et nærliggende større sted (kirke → kirkebyen, gods → landsbyen). Er identiteten usikker, skrives intet automatisk.
  Undtagelse: søgefund uden for kerneområdet skrives højst som `omtrentlig`, selv når punktet er stedet selv; dér
  gælder forbeholdet kontrollen af identiteten, ikke punktet.
- **`place.wikidata_qid` betyder altid »dette sted ER emnet« (PE 4/12, valg A efter stikprøve-runde 1 og en
  Fable-vurdering).** Er punktet lånt fra et større sted (gods → landsby/kommune, kirke → kirkeby, stednavn fundet som
  alias på en kommune), skrives koordinat, kilde `wikidata` og `omtrentlig`, men intet QID; långiverens QID står i
  ændringssættets beskrivelse (»punkt lånt fra Q…«) og i matchfilen (`qid_rolle`). Har stedet sit eget emne med et
  groft punkt (fx et slot, hvis Wikidata-koordinat er landsbyens), beholder det QID'et. Så kan #602, en genimport og
  et senere Wikidata-link bruge feltet som identitet uden at se på `koord_sikkerhed`. Et nyt felt til punktets kilde
  (`koord_qid`) blev fravalgt: det kræver ny DDL og ville efter en 7b-finalisering ugyldiggøre dens fortrydelse.
  Følge for #602: en redaktørs flytning af punktet skal sende det eksisterende QID med til `saet_stedkoordinat`, der
  overskriver alle proveniensfelter.
- **Usikkerhed som blød skygge (PE 4/12, spor 4):** lånte punkter kan senere få en blød bordeaux skygge uden skarp
  kant (opacitet ca. 0,12, radius i meter efter långiverens type, kun ved indzoom, ingen animation) i stedet for
  arealer; arealer fravælges, fordi Wikidata kun har punkter og nutidige grænser er historisk forkerte. Ikke i spor 2 (#627).
- **Ingen kildelinje for koordinaterne (PE 4/12, efter merge af #631):** kortet nævner ikke Wikidata. CC0 kræver ingen
  kreditering, og to steder har andre kilder (`redaktoer`, `ukendt`). Proveniensen står fortsat pr. sted i
  `place.koord_kilde`. Grundkortets egne kildelinjer (Protomaps/OpenStreetMap) er uberørte. Minikortene får heller ikke
  forklaringen »Hult punkt = omtrentlig placering« (for lidt plads); en forklarende linje under et minikort kan komme
  sammen med #627.
- **`place.type` er et lukket vokabular** (`place_type`: gods, kirke, bygning, gade, bydel, by, sogn, herred, amt, land,
  region, andet; invariant 9), håndhævet af triggeren `trg_place_domaene` sammen med `koord_kilde` og `koord_sikkerhed`
  (NULL tilladt). Land og region har aldrig koordinat (CHECK). `parent_id` må ikke danne en cyklus.
- **`estate.godssted_id` frem for at flytte `estate.sted_id`** (review H2): `sted_id` forbliver godsets sogn. Fortryd
  sammenligner og skriver kun kolonner i snapshottet, så ældre UPDATE-sæt på `estate` (fx #471's omdøbninger og
  sammenlægninger) fortrydes fortsat uden force og rører ikke `godssted_id` (bevist i
  `tests/sql/test-kort-spor2-upgrade.sh`). Et gods kan ikke have et område (sogn, herred, amt, land) som godssted
  (`trg_estate_godssted`, begge veje). Kendt rest: `red_sammenlaeg_estate` tager ikke `godssted_id` med; det løses i #602 del B.
- **De fire nye kolonner er redaktionelle, ikke afledte:** de versioneres (ingen `skip_cols`) og står ikke som `cache` i
  7b L0's `private.creation_import_projektion()`. Kataloget kræver kun afledte og importens egne mutable felter dér, og
  `place`/`estate` er allerede klassificeret (`slettes`); katalogvagten og testgruppen `katalog` er grønne uden ændring.
- **DDL'en skal i prod før nogen 7b-import finaliseres** (spec G.1, review H7): 7b's efterbillede er en sha over hele
  rækken, så kolonner lagt til efter en finalisering ville ugyldiggøre dens fortrydelse. Linjen står også i
  `docs/superpowers/specs/2026-12-01-7b-samlet-importvej-design.md` §6.5.
- **Forklaring af hule punkter (PE 3/12):** projektejeren valgte (c) en fast tekstlinje »Hult punkt = omtrentlig
  placering« ved kortet (web og mobil; vises kun med mindst ét omtrentligt punkt) i stedet for spec F's klikboks. At
  linjen ikke vises i minikortene, er en implementeringsbeslutning, ikke projektejerens; på mobil er minikortet den
  eneste kortvisning på godssiden og i »Livsrejse«, så touch-læsere dér ser kun det hule punkt. Et tryk, der viser forklaringen før navigation (b), kan komme senere. Kildelinjen »Koordinater:
  Wikidata« er uændret.
- **Prod-rækkefølge (slutreview M4):** DDL → data → merge af PR'en. Datablokken kræver kun DDL'en, og ellers ser læserne
  hule godspunkter og en kildelinje uden data. Merge før DDL lægger godslisten ned.
- **Før DDL'en:** `docs/runbooks/2026-12-03-kort-spor2-forudsaetning.sql` (kun læsning) måler alle place-events mod de nye
  regler, tæller koordinatændringer og måler de levende place-rækker (type uden for vokabularet, parent_id-cyklus m.m.);
  et tal > 0 stopper. Et fjerde tal, `7b_finaliseret`, tæller finaliserede 7b-skrivninger (gemt `after_sha256`) på
  `place`/`estate` og håndhæver rækkefølgen »DDL før finalisering« (slutreview I1). DDL'en bliver liggende ved fortryd af data (spec G.5);
  `docs/runbooks/2026-12-03-kort-spor2-ddl-fortryd.sql` fjerner den kun, så længe intet gods har
  `godssted_id` og intet sted har en anden proveniens end backfillens (`KORT_SPOR2_DATA_FINDES`), og efter at klienterne er rullet tilbage.

## BESLUTTET: enkeltposter rettes i data; en visningsregel, der kompenserer for et dataproblem, er midlertidig (2026-12-03)

> Projektejeren 3/12, efter #541's fjerde visningslag (#598): »behold 598, lav oprydnings-issue og skriv
> tommelfingerreglen«. Oprydningen er #603.

- **Hvorfor:** #545, #563, #591 og #598 løste i visningen (`packages/core/src/editionFacts.ts`) et problem, der opstod i
  importen: en omtale blev oprettet som en ny person i stedet for at følge bogens henvisning. Hvert lag var generelt og
  målt, men tilsammen gør de visningskoden sværere at ændre og øger risikoen for et falsk ✓.
- **Tommelfingerregel:**
  1. **En enkeltpost rettes i data** gennem evidenskæden: OCR-rettelse, »Ret«, markering (`red_marker_post`),
     record_persona-ceremoni eller et ark. Eksempler: »Dillev« → »Ditlev« (§80), Claus 935's tekst (§81).
  2. **En visningsregel kun for en skrivemåde, bogen bruger generelt** (fx kaldenavn i parentes, »til <gods>«), aldrig
     for at ramme bestemte poster. **Aldrig person-, post- eller fakta-id'er i app-koden.**
  3. **En regel, der kompenserer for et dataproblem, er midlertidig.** Den mærkes `MIDLERTIDIG (#NNN)` i koden og peger
     på det issue, der fjerner den, når dataene er rettet ved kilden. Den skal måles mod prod (hele visningen
     sammenlignet før og efter), før den merges.
  4. **Hellere data-markering end udledning:** kan en afgørelse gemmes som data med kilde (som #563's
     `henviser_til`/`fejlpost_af`), foretrækkes det frem for en regel, der gætter ud fra rækkernes form.
- **Konsekvens:** #598 beholdes som midlertidig og fjernes sammen med de udledte dele af #545, #563 og #591 i #603,
  når genimporten (7b, #424) skriver omtaler som henvisninger.

## BESLUTTET: 1939-importfejl i #587 rettes med redaktionens skriveveje, uden at miste bogens udsagn (runde 1, 2026-12-02)

> Projektejeren 2/12: »ja, start runde 1«. Kontrolleret afbrydelse af 7b (roadmap, B13): grund = 1939-data, som
> læserne ser forkert (fund fra #409's gennemgang); slut = runde 1's kørsel i prod; retur = 7b's PR 2.

- **»Ikke et gods« frem for sletning:** et godsnavn, der ikke er et gods (»o.s.v.«, en hel sætning om en skænkning),
  markeres `ikke_gods` (#471's ordning). Ejerforholdet og påstanden bliver, men skjules for læserne. De to fund (estate
  284 og 230) var allerede markeret af #471 og er ikke med i kørslen.
- **Fejllæst godsnavn lægges sammen:** »Kain« er bogens »Kalø (1690)«; `red_sammenlaeg_estate` flytter ejerforholdet til
  Kalø og bevarer citatet.
- **Omtaleår læst som begivenhed trækkes tilbage:** »Peter von Ahlefeldt, der nævnes 1456« gav både en vielse og en
  fødsel i 1456. Konklusionerne får status `tilbagetrukket` (`red_tilbagetraek_fakta`); påstandene bevares (invariant 1).
  Til forskel fra »forkert person« ovenfor er påstanden bogens tekst, blot fejlklassificeret. Læserne (web, mobil,
  `public_person_facts`) viser kun afklarede og omstridte konklusioner; Redaktionens familieark ignorerer status og
  viser fortsat vielsen (rest i #587).
- **Dobbelt relation fjernes:** når samme kilde giver samme person samme gods to gange (Kaltenhof på 1183), fjernes den
  række, der intet tilføjer (ingen periode, intet citat), med `red_slet_relation`. Udsagnet står fortsat på den anden.
- **Note på forkert ægteskab flyttes** til det ægteskab, bogens sætning handler om (note 1454 → familie 752).
- **Bevidst ikke rørt:** tomme familier (714, 717-721, 723-731): 717-731 er mål for importens uforanderlige
  forældrepåstande, og 714 er Henrik 927's eneste familie, hvor bogens »Sønner: VI« mangler. Hemmelmark (1692-97) står i
  bogen hos både 1137 og 1148. Armgard 1203 (f. 1679, moderen † 1678) er bogens egen modsigelse; 2018-20 giver også
  † 1678. »Hoick« er et rigtigt navn. Iven 1013's og Ditlev 1802's 1939-fragmenter vises allerede ikke for læserne
  (oversigtsreglen, målt som anon 2/12), og 1802 er via `samme_som` et alias for 172 ligesom 986 (link, ikke merge);
  begge bliver. »Billow« (1822, Calamari: »Bülow«) rettes i kvalitetsarket. Kørsel:
  `docs/runbooks/2026-12-02-587-runde1.sql` (+ `-fortryd-test.sql`).
- **Runde 2 (2026-12-03, projektejeren: »ja«): Claus 935 får sin egen 1939-tekst med `record_persona`** (§32's
  ceremoni, `record_persona_ceremoni.sql` uændret; 7b-forundersøgelsen K10: »genbruges hvis behov«). Samme afbrydelse;
  slut = kladden publiceret. Ingen ny DDL og ingen ny overflade: ét kort (identitet 935 + placering som Henrik 934 under
  »III.«), afgjort af projektejeren på et lokalt kortark, hvis sha bindes i wrapperen. Kildens post er afkortet (slutter
  »… Vidner Hr. Henrik«; bogens »Reventlow og Otto Reventlow. — Sønner: IV C.« ligger i ingen post); projektejeren
  tilføjer halen i kladden sammen med OCR-rettelserne, som for Henrik og Iven. Fortrydelse = restore af backuppen
  (evidensrækkerne er append-only). Fragment 604 (ubundet, usynligt) røres ikke. Manifest:
  `docs/runbooks/2026-12-03-587-runde2-manifest.sql`.

## BESLUTTET: ejerforholdenes periode er en afledt projektion af periode_raw i fem egne kolonner, relation.ejerperiode_* (kort spor 3, 2026-12-02)

> Projektejeren valgte »afledt felt« efter Opus-review af delspec'en 2026-12-02 og »egne felter« samme dag, da #530
> (§73, ændringssæt 7598) havde sat `relation.period_type = 'floruit'` på 27 embeder som redaktionel markering. Spec:
> `docs/superpowers/specs/2026-12-02-kort-spor3-perioder-design.md` (»Redesign«, §B-D). Blok `kort-spor3-perioder`.

- **Hvad:** fem nye kolonner på `relation`: `ejerperiode_start_min`, `ejerperiode_start_max`, `ejerperiode_end_min`,
  `ejerperiode_end_max` (date) og `ejerperiode_type` (text). På et ejerforhold (relation med `objekt_type = 'estate'` og
  rollen ejer, medejer, panthaver, forpagter eller lejer; uanset subjekt) er de altid `private.laes_periode(periode_raw)`;
  på alle andre relationer er de NULL. Triggeren `trg_relation_periode` sætter dem ved enhver INSERT og UPDATE og
  overskriver eksplicit skrevne værdier. Teksten forbliver det eneste, der skrives og journalføres. Triggerfunktionen er
  SECURITY DEFINER (den beregner kun ud fra rækken selv), så også en rolle uden adgang til skemaet `private` kan skrive
  relationer.
- **`start_min/start_max/end_min/end_max/period_type` forbliver redaktionelle felter:** triggeren rører dem aldrig, og de
  versioneres som hidtil (#530's `period_type`, som web og mobil læser i `embedeEtiket.ts`). Første udgave lagde
  læsningen i netop de felter og gjorde dem til `skip_cols` for hele `relation`; det ville have gjort #530's markering
  uversioneret, og verify-vagten fangede det før prod-DDL.
- **Hvorfor ikke på påstanden:** `assertion` har kun ét datointerval og kan ikke bære både start og slut, og den valgte
  påstands `date_raw` er lig `periode_raw` på alle ejerforhold. Kolonnerne er derfor en projektion af teksten som
  `person.visning_*` (invariant 4), ikke et nyt kildeudsagn: ingen ny `grund`, ingen undtagelse fra invariant 1 og ingen
  journalrække i `paastand_korrektion`. Påstande og konklusioner røres ikke.
- **Fortryd uberørt:** `skip_cols` for `relation` i `version_pk_registry` er præcis de fem `ejerperiode_*`. `log_change`
  logger dem ikke, fortryd sammenligner uden dem, og en ren genberegning logges ikke. Ældre ændringssæt (uden
  kolonnerne) fortrydes fortsat uden `force`, også #530's; triggeren genberegner kolonnerne fra den genskabte tekst.
  Engangsberegningen i blokken er `UPDATE … SET periode_raw = periode_raw` på alle ejerforhold uden ændringssæt.
- **Afvigelse fra det overordnede kortdesign:** det sagde »journalført i ændringssæt«. Det journalførte er teksten.
- **Konsekvens for writere:** ingen writer skal huske kolonnerne (heller ikke 7b's promotion); en værdi skrevet som
  kildeudsagn bliver overskrevet. `red_ret_ejerforhold` validerer perioden med læseren (omvendt periode afvises; »-†«
  godtages). `period_type` og `ejerperiode_type` er lukkede lister (CHECK `relation_period_type_chk` og
  `relation_ejerperiode_type_chk`, invariant 9), og `relation_ejerperiode_orden` er `relation_periode_orden` på de nye
  kolonner. `ejerperiode_type` står i sletteinventarets undtagelser som kontrolleret værdi, og de fem står som `cache`
  i 7b L0's `private.creation_import_projektion()` (afledte felter, som en import må lade triggeren ændre). db-verify-enheden
  `kort-spor3-perioder` kræver, at alle ejerforhold har læsningen, at ingen andre relationer har `ejerperiode_*` sat, og
  at `skip_cols` for `relation` er præcis de fem nye kolonner (aldrig `start_*/end_*/period_type`).

## BESLUTTET: en importeret påstand, som importen hæftede på den forkerte person, fjernes (#409, 2026-12-02)

> Projektejeren 2/12: »forbered rettelserne som du foreslår«.

- **Problemet:** 1939-efterudtrækket koblede Calamari-teksten på den forkerte post (samme løbenummer i et andet
  slægtled, eller en uplaceret post), og fakta blev udtrukket af den. Personens egen tekst blev senere rettet, men
  fakta blev ikke udtrukket igen. Tre personer har seks datopåstande fra en andens tekst: 1070 Christian Albrecht
  (Magdalene Sophie 1079's fødsel 1745, død »s. A.« og begravelse), 1808 Hr. Otto (Anne til Søbo 1462's død 1587 og
  begravelse) og 1813 Carl von Carlstein (Engelke Westphalen 951's død »kort før 1761«). Desuden står 1109 Ditlev som
  eneste part i et ægteskab (familie 722) fra Henning Reventlow 960's tekst; Hennings ægteskab med Dorothea von
  Lehsten står rigtigt som familie 395. Navnenes citater hos 1070, 1808 og 1813 gengiver også den forkerte tekst, men
  navnene er rigtige; citaterne sættes til personens egen tekst (projektejeren: »ret også citaterne«).
- **Kontrollens rækkevidde:** alle 1939-poster med kobling til segmenteringen (udtrækstekst mod postens egen tekst,
  uanset datoer; 16 mistænkelige, gennemgået, ovenstående er de reelle) og alle 1939-datocitater mod personens egen
  tekst i databasen. 2018-20: 1.482 datopåstande sammenholdt med personens egen tekst (ord eller tal), ingen fra en
  andens tekst; 535 har ingen tekst at sammenholde med og er ikke kontrolleret.
- **Afgørelse:** sådan en påstand er ikke bogens udsagn om personen, så invariant 1 (påstande overskrives aldrig)
  beskytter den ikke. Den fjernes med faktum, konklusion og citation, når faktummet ikke har andre påstande, og
  citatet beviseligt står i donorens tekst og ikke i personens egen. Et ægteskab uden anden part og uden andet indhold
  fjernes på samme grundlag; en note flyttes til det rigtige ægteskab. Ét ændringssæt pr. person
  (`importfejl-forkert-person: …`), fortrydeligt med `red_fortryd_change_set`. Kørsel:
  `docs/runbooks/2026-12-02-importfejl-forkert-person.sql`.
- **Ikke her:** læsefejl i en rigtig påstand (fx 1271 »3 Febr. 1873« for 8 Febr. 1878) rettes i kvalitetsarket, og
  manglende 1939-tekster (Emeke 933, Claus 935, som kun har et fremmed tekststykke) hører til biografiteksternes
  kildeposter og har sit eget issue.
- **Følge:** tre af påstandene (11937, 13442, 13449) fik grænser ved #409's `datolaesning-v1` (§68, sæt 7119, 7562,
  7563). Deres journalrækker bliver stående. Skal §68 fortrydes i sin helhed, giver de tre sæt divergens (påstandene
  findes ikke), og fortryd-scriptet stopper: fortryd så denne kørsel først, eller fortryd §68 uden de tre sæt.

## BESLUTTET: et embede, der kun er belagt på datoen, vises som »nævnt som …« (#530, 2026-12-02)

> Projektejeren 2/12 valgte »kvalifikator + gennemgang« og ordlyden »nævnt som … 1333«.

- **Problemet:** bogens konvention »<dato> <embede>« betyder tiltrædelse. »var 1675 ritmester« og »1333 (7. aug.)
  beseglede som landstingshører« siger kun, at personen havde embedet den dag (floruit, invariant 5). Alle 506 embeder i
  prod har perioden kun som tekst (`periode_raw`, `date_raw`). Udtrækket tog ikke ordene »var« og »beseglede som« med,
  så læseren ikke kan skelne de to.
- **Data:** den eksisterende kvalifikator `floruit` bruges, så der kommer intet nyt vokabular. Pr. embede, som
  projektejeren har markeret i afgørelsesarket, lægges en ny påstand med `date_qualifier = 'floruit'` og uændret
  `date_raw`. Citationen kopieres, konklusionen flyttes, og den gamle påstand bevares (invariant 1). Visningsfeltet
  `relation.period_type = 'floruit'` sættes i samme hug, som `red_ret_ejerforhold` opdaterer rolle og periode.
  Det sker i én dataceremoni (`docs/runbooks/2026-12-02-embede-naevnt-som-530.sql`, ét ændringssæt, fortrydes med
  `red_fortryd_change_set`). Der er ingen ny writer og ingen DDL. Arket omfatter 67 rækker af 452 embeder med periode
  (kun afdøde og ikke-private): »var/nævnes« foran datoen, »beseglede/som …« efter den, eller perioden står ikke ordret
  i teksten. Kandidaterne er fundet af en grov ordregel, og hver række er afgjort af projektejeren. Udfaldet er 27
  »nævnt som«, 38 tiltrædelse og 2 »andet«. Seks svar blev rettet efter en gennemgang mod bogens ordlyd med
  projektejerens ja: »var 1320«, »var mellem 1477 og 1482« og »var efter 1559« blev »nævnt som«; »s.å. (23. juni)
  virkelig fændrik«, »s.å.- kansler« og »fik 1513 … kanonikat« blev tiltrædelse. Begge svar-sha'er står i runbookens
  målblok. Den ene »andet« (relation 389, gehejmeråd) er en udtræksfejl i selve perioden: bogen siger
  »1628 (14. juni)-1632«, data siger »1632-«. Den rettes med »Ret« og ikke her.
- **Visning:** én regel i `@daa/core` (`embedeEtiket`), brugt af web og mobil: `period_type = 'floruit'` giver
  »nævnt som <embede>« ved datoen. Anon har allerede select på `relation.period_type` (målt i prod), så der kommer ingen
  ny anon-flade.
- **Scope:** en redaktionel rettelse af eksisterende data som #388's navnerettelser, ikke en ny import-fortolkning.
  Den hører derfor ikke under genimportprogrammets aktive mål (7b). Udtræksreglen »var/nævnes/beseglede som <embede>
  <dato> = belæg, ikke periode« er noteret som krav til næste udgaves import i #424.
- **Kendt rest:** retter en redaktør senere sådan et embede med »Ret« (`red_edit_oplysning` på relationen), bliver
  `period_type` stående, og den nye påstand får ikke `floruit`. Med én redaktør og 1-2 dusin rækker er det en
  driftsregel: tjek visningen efter en rettelse. En writer, der holder `period_type` i takt med den valgte påstand,
  tages, når redaktionen får en egen embedsformular.

## BESLUTTET: sidebilleder fra DAA 1948, Bardenfleth-stamtavlen, må læses af en model (OCR-øvelse, 2026-12-02)

> En øvelse i OCR-kvalitet: de fleste kommende udgaver er scannede og har kun et OCR-tekstlag (her ABBYY FineReader).
> Lad en model læse sidebillederne, og sammenlign med tekstlaget. Ingen import, ingen databaseændring.

- **Beslutning (projektejeren 2/12):** sidebillederne og tekstlaget for PDF-side 516-542 i `Årbøger/DAA 1948.pdf`
  (Bardenfleth-stamtavlen: tekst og planchetekster) må sendes til en model.
  PDF'en skal have sha256 `d0cf27148ae28a8fcf959e5348470783534e533c4131678f58e7bf10943abcc2`.
- **Undtagelse fra invariant 8, fordi** stamtavlen nævner personer, der kan leve i dag (født op til 1920'erne). Det
  er en trykt, offentligt tilgængelig udgave (Danskernes Historie Online). Læserne er Claude-subagenter
  (Opus/Sonnet), og der bruges ingen andre leverandører. Undtagelsen gælder kun dette sideinterval; andre sider i
  1948 og andre udgaver kræver hver deres beslutning.
- **Håndhævelse:** `ocr_forbered.py` kender udgaven via allowlisten `MODEL_TILLADTE_SIDER` (sha256 + sideinterval) og
  udtrækker ikke andre sider (fail-closed).
- **Opbevaring:** transskription, læsninger, afgørelsesark og rapport ligger kun i den gitignorerede
  `work_1948_bardenfleth/` (filer 0600). Repoet er offentligt, så committede scripts og tests indeholder ingen
  bogtekst.

## BESLUTTET: kortets grundkort er Protomaps' hostede tjeneste i POC'en (2026-12-02)

> Spor 1 af kortvisningen. Design: `docs/superpowers/specs/2026-12-02-kortvisning-design.md`, plan:
> `docs/superpowers/plans/2026-12-02-kortvisning-spor1.md`. Selvhosting er #397 C12.

- **Hvorfor:** kortene skal ligne en gammel kobberstukken landkort-tegning i stedet for standardkort. Det klarer
  vi med DAA-stilen i `@daa/map-style` (bygget på `@protomaps/basemaps`) oven på Protomaps' hostede fliser. Det er
  det hurtigste i POC'en og kræver ingen egen kortserver.
- **Vilkår:** Protomaps' gratis hostede API må kun bruges ikke-kommercielt. Det passer til POC'en (gratis for
  foreningens medlemmer, ingen betaling). Før abonnement og lancering skal fliserne selvhostes (PMTiles på R2
  eller tilsvarende), så vi hverken bryder vilkårene eller er afhængige af en tredjepart. Det punkt hører under
  #397 C12 og skal være løst før lancering.
- **Nøglen er offentlig og beskyttes af domænelisten:** `VITE_PROTOMAPS_KEY` (web, Vercel Production + Preview)
  og `EXPO_PUBLIC_PROTOMAPS_KEY` (mobil, `mobile/.env`) ligger i klientbundtet, som alt andet i klienten. Beskyttelsen er
  den tilladte-origins-liste, som nøglen oprettes med: produktionsdomænet, projektets egne preview-domæner og
  `localhost`. **Ikke** `*.vercel.app`, for så kunne enhver Vercel-side bruge vores kvote. Vite bager nøglen ind
  ved build, så en ny udrulning kræves, når den er sat. Uden nøgle viser kortet papirbaggrund med punkterne og
  kalder ingen eksterne adresser. Mobilens WebView har `baseUrl` = produktions-URL'en, så nøglen får en rigtig origin.
- **Ingen ny anon-grant:** ændringen rører ikke databasen. Kun CSP'ens `connect-src` får
  `https://api.protomaps.com`; `demotiles.maplibre.org` er fjernet.
- **Kildeangivelse:** OpenStreetMap og Protomaps angives på alle kort (kompakt på minikortet, fuldt på de store), som
  datalicensen kræver.
- **Skrifter og versionering:** EB Garamond ligger som glyph-PBF'er i `web/public/kortfiler/glyphs-v1/` (byggenoter
  i `docs/kort-glyphs.md`). Filerne er `immutable`-cachet med CORS `*`, så en ny skriftbygning får en ny mappe
  (`glyphs-v2` …) og ændrer aldrig en eksisterende. `vercel.json`'s rewrite udelader `kortfiler/`.
- **Miljøfiler:** `web/.env.local.example` og `mobile/.env.example` kunne ikke opdateres i spor 1 (adgang til
  `.env*` er spærret), så begge variabelnavne står her og i CLAUDE.md.

## BESLUTTET: 7b's samlede importvej er godkendt; påstande kan slettes ved fortrydelse af en import (2026-12-02)

> Projektejeren 2/12 godkendte spec'en `docs/superpowers/specs/2026-12-01-7b-samlet-importvej-design.md` efter
> byggertjek, Codex-review runde 1-5 (sidste: GO), Opus' dom over runde 1 og Fables designreview (»godkend med
> ændringer«, indarbejdet). Valgene står i spec'ens §5, hovedsessionens valg i §11.

**Besluttet:**
1. **Spec'en er godkendt** og er grundlaget for planerne L0, L1a, L1b, L2, L3, L4 og L5.
2. **Undtagelse fra invariant 1 (påstande overskrives aldrig):** fortrydelsen af en import sletter importens egne
   påstande (og personer, fakta, familier, identitets- og publiceringsstrømme). Undtagelsen gælder kun når alle fire
   betingelser er opfyldt:
   - kun rækker, importen selv har skrevet (efter skrivelistens nøgler, med optælling);
   - kun mens importen er skjult, eller inden for vinduet efter publicering. Vinduet lukker ved den første
     redaktionelle ændring på en række i importen eller efter 14 dage;
   - kun med indholdskontrol under lås;
   - kun med en komplet kopi af hver slettet række i fortrydelsens audit, som ligger på personsletningens inventar uden
     klientgrants.
   Skelettet (slægt, linjer, skema, records, personas og placements) bliver stående og genbruges. Begrundelse: at
   markere påstande som trukket tilbage ville efterlade skjulte personer og fakta (et faktum kræver sit subjekt) og
   spærre en genkørsel (spec §5.6).
3. **Pkt. 9 nedenfor justeres:** ingen parallelle DB-spor *i 7b's ceremonivinduer*, ikke i hele perioden.
   - Et ceremonivindue løber fra generalprøven, til prod-ændringen er verificeret.
   - Mellem vinduerne må andre sessioner lægge databaseændringer i prod, hvis de er i main, før 7b's næste
     generalprøve.
   - Hovedsessionen varsler før hvert vindue (spec §6.5).
4. **Pkt. 11 nedenfor erstattes af et reviewloft pr. leverance:**
   - én Codex-runde på planen og én på diffen, Opus afvejer;
   - én ekstra runde kun ved et HØJ-fund;
   - Fable kun på L0 og L1b, aldrig i en dynamisk workflow.
   Overskridelse kræver én linje her (B13).
5. **»Fuld paritet« (pkt. 10) præciseres som en generisk model:** alle kendte kategorier får promotionsregel og
   writerform. Det, s. 370-384 har, bliver `integreret ende-til-ende`. Resten prøves på opdigtede data og er `isoleret
   implementeret`, indtil en slægt har dem.
6. **Henvisninger til Reventlow forbliver tekst**, og de 5 unummererede efter VI-43 bliver slægtsmedlemmer uden
   koordinat (spec §5.5).
7. **Skøn:** 4-6 ugers kalendertid i trin 6's arbejdsform, styret af ceremonier og projektejerens kort, ikke af koden.
8. **L0-planen (projektejerens valg 2/12)**, `docs/superpowers/plans/2026-12-02-7b-l0-fundament.md`:
   - skrivelisten fanges af én fælles trigger på alle tabeller (designvalg 1), ikke af logkald i hver writer;
   - skrivelisten er en begrundet undtagelse i personsletningens katalog (designvalg 8);
   - **overskridelse af reviewloftet (pkt. 4):** en tredje, smal Codex-runde på planen, kun på rettelsen af runde 2's
     fund B2 (snapshotvinduet i sammenligningen). Grund: rettelsen er nyt design, der ellers først ville blive
     efterprøvet i diffen;
   - udførelse subagent-drevet.

**Åben backlog (i #424):**
- klikbare links fra Walstorp/Muggele-biografier til Reventlow og omvendt;
- generalisering af billedværktøjet (2018-20-navngivet) ved første slægt med billedsektion;
- mekanismen for udskudte rækker, der bliver synlige gennem en allerede offentlig person, når en måling kræver den.

## BESLUTTET: beslutningspunktet efter trin 6 — fortsæt med 7b; von Walstorp og von Muggele er første nye slægt (2026-12-01)

> Projektejerens valg 1/12: Walstorp og Muggele skal være »første bevis på, at metoden kan klare nye slægter, før
> projektet fortsætter«, og de runder, Reventlow fik i separate omgange, skal samles til én importvej for fremtidige
> nye slægter. Foreningens accept gives af projektejeren som projektejer.

**Baggrund:** Beslutningspunktet efter trin 6 har stået åbent siden 2026-11-22 (stop, 7a eller forelæg foreningen).
DAA 2018-20-særtrykket rummer ud over Reventlow to beslægtede, uddøde slægter: von Walstorp (bogens linje VI, den
holstenske, s. 370-380, og VII, den danske, s. 381-382) og von Muggele (VIII, s. 383-384), i alt 68 nummererede
poster. Alle personer er døde (senest 1671), så invariant 8 og B10's juristdel berøres ikke. Ingen af dem findes i
prod; prods 2018-20-rendition dækker kun s. 93-247. Reventlows nuværende data er ikke kommet fra én import, men fra
kæden (trin 1-6) plus flere senere runder med eget værktøj (godser #471, datoer #409, hændelser #130, billeder,
floruit, navneform), hvoraf nogle kun virker for Reventlow.

**Besluttet:**
1. **Beslutningspunktet lukkes med »fortsæt med 7b«.** 7a er ikke valgt nu, men forbliver en mulig senere prøve.
   Aktivt programmål i roadmap og status: trin 7b.
2. **Kandidat:** von Walstorp og von Muggele fra DAA 2018-20 (source 1), s. 370-384, med de dele af indledning,
   heraldik og noter, der angår dem.
3. **Foreningens accept** (2026-10-28 pkt. 3) er givet af projektejeren for denne kandidat. Foreningens samlede data
   er ikke omfattet og kræver fortsat en særskilt beslutning og B10's juristdel.
4. **7b's leverance udvides til én samlet importvej for en ny slægt:** alle runder, Reventlow fik i separate omgange,
   indgår som trin i samme vej. Runder med Reventlow- eller udgavespecifikt værktøj generaliseres eller erstattes;
   nye permanente overflader må ikke være editions- eller slægtsnavngivne (vision, målarkitektur).
5. **Hvad beviset dækker:** oprettelse af en ny, uddød slægt gennem kæden, i en udgave kæden allerede håndterer. Det
   beviser **ikke** målarkitekturens »en tredje årbog uden nye permanente overflader«, og heller ikke levende personer
   eller præsenslister (alle personer i s. 370-384 er døde); de punkter står åbne for fremtidige slægter.
6. **Rækkefølge:** (a) forundersøgelse (læse-kun målinger: opret-benets faktiske stand, runde-inventar, kildegrundlag
   for s. 370-384, appens klarhed til flere slægter, `ny-udgave-erfaringer.md` udfyldt for 6b-6e); (b) én spec for
   den samlede importvej inkl. opret-benet, med reviewbudget i hovedet (roadmapkrav 7) og ceremoniernes vægt afgjort
   ud fra, at data kun angår døde personer; (c) plan; (d) implementering og prod.
7. **To selvstændige slægter** (projektejeren 1/12, efter forslag F1): Walstorp og Muggele oprettes hver som `slaegt`,
   ikke som linjer under Reventlow. Bogen omtaler dem overvejende som egne slægter (»Stamtavle over slægterne …«;
   »Slægten von Walstorp har fælles agnatisk oprindelse med slægten von Reventlow«; Reventlow »opdelt i fem linjer«,
   VI-VIII »stam- og våbenbeslægtede linjer«, s. 4, 20-22), men medtager dem i samme stamtavle med fortløbende
   nummerering og kalder dem ét sted »sidelinjer« (s. 22). Bogens nummerering VI, VII og VIII bevares som kilde 1's
   koder i stamtavleskemaet, så kildevisningen stadig siger »DAA 2018-20, VI, nr. N«. Bogen fastslår fælles
   agnatisk oprindelse og samme våben, men ingen sammenhængende stamrække (for Muggele heller ikke, om den er udgået
   af Reventlow eller Walstorp). **Forbindelsen modelleres ikke** (ingen fælles stamfar, ingen slægt-til-slægt-
   relation); den beskrives i slægtens tekst, fx bogens egen indledning s. 21-22.
8. **B4's rækkefølge justeres** (efter forslag F2): opret-benet specificeres med Walstorp/Muggele som første rigtige
   prøve; 1939's 16 `[NY]`-records (#160, lukket 2026-11-30 uden oprettelse; flere er oversigtslinjer) bliver anden
   prøve. *Justerer* B4 (2026-10-27) og 2026-10-28 pkt. 4 for opret-benet.
9. **Ingen parallelle DB-spor under 7b's implementering** (efter forslag F3): igangværende databasearbejde (#541,
   #389/#566, #422's måling) afsluttes særskilt, før 7b's DDL og generalprøver begynder; web- og docs-arbejde må køre.
   Når 7b når sin første DDL-generalprøve, giver hovedsessionen de øvrige sessioner besked.
10. **Fuld paritet med Reventlow, bygget i trin:** importvejen leverer alle kategorier Reventlow har i dag (inkl.
    dåb, begravelse, dekorationer, embeder, godser, floruit, adling, hændelser og billeder), med de senere runders
    regler indbygget fra start. Én spec; implementering og afprøvning i trin (rygrad → fakta → godser og embeder →
    formidling); Walstorp/Muggele skrives til prod skjult og publiceres samlet, når hele vejen er kørt.
11. **Reviewbudget (roadmapkrav 7, B13):** for 7b intet fast loft. Hovedsessionen bruger de reviews (Codex, Opus,
    Fable), den sagligt vurderer nødvendige, uden at spørge først; Fable bruges aldrig inde i en dynamisk workflow.
12. **Ceremonier:** dump med ekstern `age`-kopi og generalprøve på en prod-ækvivalent kopi før hver prod-skrivning,
    også selv om alle personer er døde. Det er prod-sikkerhed, ikke GDPR.

## BESLUTTET: en fejl i en hændelse rettes i kilden, ikke på hændelsen (#558, 2026-12-02)

> Projektejeren 2/12 fulgte anbefalingen i #558 (punktet »Hændelser«).

- **Hvorfor:** hændelserne er en regenererbar projektion af bogens tekst (`/daa-haendelser`). Ved genindlæsning
  bevares kun redaktørens markering (`red_set_haendelse_status`), ikke teksten. En rettelse direkte på hændelsen ville
  blive overskrevet og ville stå uden kilde (invariant 1).
- **Fejl i bogens tekst eller i en oplysning** (fx forkert årstal, OCR): ret den underliggende oplysning eller teksten
  (»Ret læsefejl« / personens fakta) **og skjul hændelsen straks**. Genindlæsningen sker ikke af sig selv: ingen trigger
  genbygger hændelser (målt 2/12), det er et manuelt trin med en sprogmodel (`/daa-haendelser`). Hændelsen udtrækkes af
  personens tekst, så kun en rettelse i teksten ændrer den ved genindlæsning; en rettet oplysning gør ikke. Efter
  genindlæsning: se den nye hændelse og vis den igen, hvis den er rigtig.
- **Bogen har ret, men udtrækket har misforstået den:** skjul hændelsen (status). Markeringen overlever genindlæsning.
- **Ingen ny DB-skrivevej og ingen fritekst-redigering af hændelser.** Web får i stedet en »Ret i kilden«-henvisning
  ved hver hændelse: til faktummet (`haendelse.fact_id`, 436 af 3.932 i prod 2/12), ellers relationen (`relation_id`,
  391), ellers personens tekst (`narrative_id`, alle). Laves i `Redaktion.tsx`, efter #389 (#566) er merget.

## BESLUTTET: Kildevælger i Redaktion — »bogens ord / min vurdering« bor i `citation.kvalitet` (#389, 2026-12-01)

> Projektejeren 1/12 (valg 1A og 2B). Spec `docs/superpowers/specs/2026-12-01-kildevaelger-redaktion-design.md`.
> Redaktøren binder nu en rettelse til en bog (udgave) og en side i stedet for fritekst.

- **Reglen:** `citation.kvalitet` er `'primær'` (bogens ord) eller `'sekundær'` (min vurdering). En bundet kilde, der ikke er
  en DAA-udgave, får `'sekundær'`; en ubundet kilde har NULL. `public_person_facts.udgavens_ord` læser kvaliteten sammen med
  `assertion.uforanderlig`: `uforanderlig IS NOT FALSE OR kvalitet IS DISTINCT FROM 'sekundær'`. Importerede påstande er
  derfor altid bogens (NULL `uforanderlig` tæller som importeret).
- **Læsesiden:** `erEgen`/`udgaveForRaekker` (core) tæller kun `udgavens_ord`-rækker som udgavens egen tekst. »Min vurdering«
  vises under »Andre udsagn«.
- **Ordlyden (projektejeren 1/12):** læseren (web og mobil) ser en vurdering som **»jf. <udgave ?? titel>, s. <side>«**, fx
  »jf. DAA 1939, s. 55« — bogen understøtter værdien, men citeres ikke — med et **ⓘ**, der forklarer: »Redaktionens
  vurdering med henvisning til bogen — bogen siger ikke dette ordret.« Det gælder alle rækker med `udgavens_ord` falsk,
  også en bundet ikke-DAA-kilde. Core's `factSource` sætter `vurdering: true` og etiketten; UI'erne parser ikke teksten.
  Web: en `<button>` med tilgængeligt navn, der viser forklaringen ved mus-hover, tastaturfokus og klik/tryk. Mobil: et
  Pressable-ⓘ, der viser og skjuler forklaringen inline. **Redaktion** viser fortsat »(vurdering)« (`kildeAf`) — det er
  redaktørens egen flade.
- **Noten** er offentlig, men vises kun i Redaktion (valg 1A). »Bogens ord / min vurdering« skal vælges eksplicit, uden
  standard (valg 2B). Kun fremad: de gamle fritekst-citater kobles senere.
- **OCR-rettelse** rammer kun importerede påstande (`uforanderlig IS NOT FALSE`). Adfærdsændring: står en bundet
  redaktørpåstand for navn, fødsel eller død ved siden af importens, tilbyder OCR-arket igen importen (før #389 viste det
  `flere_importerede_facts`), som for ubundne fakta før #389.
- **Afgørelser under implementeringen:**
  - (a) »Ret oplysning« forudfylder noten også, når citatet er redaktørens eget og bundet gennem kildevælgeren
    (`uforanderlig = false` **og** `kvalitet` sat). Noten vises efter samme regel i Redaktion. Det afviger fra
    spec-teksten (note kun forudfyldt fra fritekst), men følger dens princip »aldrig lydløst tab«. Importerede citater
    giver stadig tom note. **Projektejeren 1/12 (valg A):** kravet om `kvalitet` står fast, fordi #388's 22
    scriptbundne rettelser i prod har `uforanderlig = false`, en DAA 1939-kilde, `kvalitet` NULL og en `citat_tekst`, der
    gentager hele kildeangivelsen (fx »Dansk Adels Aarbog – DAA 1939, s. 53, nr. 2«). Uden kravet stod kilden dobbelt i
    Redaktion, og »Ret« forudfyldte den lange streng som note.
  - (b) Genmarkering af »forældre ukendt« forudfylder også noten, fordi en markering altid er redaktørens egen.
  - (c) Medlemmer (ikke-redaktører) beholder fritekst-kildefeltet fra før #389. Forslag (`red_suggest`, #128) tager endnu
    ikke en bog.
- **Parkeret / kendte rester:** mobilskærmen kommer i #551. Et ikke-monotont sidekort, hvis interval springer trykte sider
  over, kan give en forkert side; prod har ét monotont sidekort. Noteret til #424. **Rettet 2/12 (#424):**
  `source_pdf_side` tjekker nu alle afsnit i kortet, der rører det trykte interval eller PDF-intervallet: de trykte
  sider og PDF-siderne skal være den samme mængde, ellers `KILDE_SIDE_FLERTYDIG` (blok `sidekort-424`,
  `docs/database-current-state.md` §72, i prod 2/12). Huller (tavler) og en dublet helt inde i PDF-intervallet tillades. Sidekortets
  CHECK strammes bevidst ikke til stigende `trykt_fra`: en hel udgave kan have flere paginationer, der begynder forfra
  (1939's stamtavle starter på trykt s. 1 ved PDF 490). Prisen: et interval, hvis midte også findes i en anden
  paginering, afvises, selv om enderne er entydige; redaktøren skriver da en entydig side.

## BESLUTTET: henvisnings- og fejlposter markeres som data og foldes under hovedopslaget (#541 rest, 2026-12-01)

> Projektejeren 1/12, også den dæmpede note for udækkede fakta. Foldningen af oversigtsomtaler (punktet nedenfor) er
> controllerens forslag 1/12, godkendt af projektejeren i previewet samme dag. Spec:
> `docs/superpowers/specs/2026-12-01-henvisningsposter-design.md`. Bygger på posten »en omtale med henvisning lægges
> ind under personens egen post« (#541, 2026-11-30) nedenfor og udvider dens undtagelse fra trin 6e §5.2 og §5.3.

- **Hvorfor:** samme person står nogle gange to gange i én udgave, og begge rækker har en koordinat dér. Det sker
  ved en henvisningspost (»…, se IV.«), en oversigtsomtale i 1939 eller et barn, bogen har to gange. Siden kunne ikke
  se, hvilken post der er hovedopslaget, og viste hvert faktum to gange.
- **Data:** to nye relationsroller, `henviser_til` og `fejlpost_af`, er kontrolleret vokabular (`vocab`). De går fra
  postens rå række-id til hovedopslagets. `henviser_til` er bogens udsagn: kilden er udgaven, og citatet er postens
  ordlyd. `fejlpost_af` er redaktionens vurdering: ingen udgave som kilde, men en påkrævet begrundelse. Begge skrives
  kun med `red_marker_post` (relation, påstand, citation og konklusion i ét change_set, som kan fortrydes). Påstanden
  overskrives aldrig. Databasens udskudte vagt afviser ved COMMIT en markering uden afklaret konklusion med en citeret
  påstand (`POSTMARKERING_KILDE`), så heller ikke `red_relation` eller en direkte skrivning kan markere en post uden kilde.
- **Undtagelse fra §5.2/§5.3:** fakta fra en post, som bogen eller redaktionen har markeret som henvisning eller fejl
  til en anden post i samme udgave, er ikke selvstændige udsagn i udgavens visning. Det, hovedopslaget dækker, vises
  ikke. Dækningsreglen er den fra 30/11. For en dato, der mangler struktur på den ene side, dækker også ens viste tekst; en
  afvigende tekst gør aldrig. Det, hovedopslaget ikke dækker, vises som dæmpet note: »DAA 1939 nævner hende også på
  s. 12: …«. Ved en fejlpost tilføjes »(formentlig fejl i bogen)«. Noten indgår ikke i puljen, så den hverken giver ✓,
  »skriver« eller »Kun i …« i en anden udgaves visning. Et omstridt faktum, et faktum med andre udsagn og et
  redaktørfaktum på posten vises som i dag. En markering til en række uden for personen, i en anden udgave eller i en
  kæde ignoreres.
- **Oversigtsomtaler** (1939) — *controllerens forslag 2026-12-01, godkendt af projektejeren i previewet samme dag*
  (»den nye preview er bedre end prod-versionen«). Oversigtsomtaler
  markeres ikke, men udledes. Koordinatens herkomst er `legacy_external_id`, og personen
  har præcis én `placement` i udgaven. Oversigtsrækken foldes under den placement på samme måde som en markeret post,
  men noten får ikke »(formentlig fejl i bogen)«. Den nævner bogens side (»på s. 9«) eller, uden side, »i oversigten«.
  Oversigtsrækkens nr er et internt id, som læseren ikke kan slå op. Grunden er målt i prod 1/12: oversigten skriver groft (et år mod
  den fulde dato, en kortform af navnet), så reglen fra 30/11 foldede ingen af de 12 grupper.
- **En note gentager aldrig linjens værdi:** er den markerede værdi ens med en linje af samme type, lægges den sammen
  med linjen i stedet for at blive en note. Det sker, når hovedopslagets faktum har andre udsagn og derfor ikke dækker.
- **Databasens koordinattjek følger kalderens synlighed og fejler lukket:** en skrivning uden redaktør-uid for en
  skjult person afvises.
- **Rodårsag:** næste import skal selv skrive markeringen. Ved »se IV«, »se nr. N« eller »(se S. N)« skriver den
  `henviser_til` og `samme_som` til hovedopslaget i stedet for en ny, ukoblet person. Det er et krav til næste udgaves
  import under genimport-styringen og tilføjes #424 sammen med PR'en.

## BESLUTTET: redaktionens POC-afgrænsning og menu (#552, 2026-12-01)

> Projektejeren 1/12 efter en gennemgang af `/redaktion` (analyse og status pr. menupunkt i #552).

- **Mål (godkendt af projektejeren 1/12):** redaktionen holder Aarbogens digitale udgave sand og læsbar —
  ret og supplér en person med kilde (A), afgør tvivl importen har rejst (B), vedligehold fælles opslagsposter (C),
  styr synlighed og forside (D), spor og fortryd (E).
- **POC-afgrænsning:** forslag fra medlemmer skal ultimativt kunne lade sig gøre, men ikke i POC (#128); UI må ikke love
  »afventer godkendelse«. Én redaktør i POC (#397 R37B-6 før nummer to). Fælles opslagsposter skal ultimativt
  redigeres i redaktionen, fordi fremtidige redaktører ikke kan arbejde med ark; i POC klares de med Claude + ark (#555).
  **Ændret samme dag for godserne:** valget blev truffet, mens det så ud til at kræve DDL. Godsernes `red_*`-funktioner
  (#471) viste sig at ligge i prod, og projektejeren valgte da at hente godsredigeringen ind nu (navn, art,
  sammenlægning, »hører under«, historik med fortryd; #555, #554 trin 2). Organisationer, kilder og våben følger ark-vejen.
- **Majorat** er en ejerskabsform, der samler gårde med periode, ikke en slags gods (bekræfter #471-beslutningen
  2026-11-26; den ældre 2C-1-note nedenfor er markeret forældet).
- **Menu:** grupperet i Indhold / Arbejdskøer / Styring. »Embeder & hverv« fjernet (embeder rettes på personen).
  »Narrativer« fjernet (rå bogtekst uden navn; tekster designes i #557, dybe links virker stadig). »Familier &
  relationer« → »Familier«, som bliver et familieark (#556). Andre menupunkter fjernes ikke uden projektejerens ja.

## BESLUTTET: 1939's datoer får deres læste grænser på samme påstand (#409, 2026-12-01)

> Projektejeren 1/12. Afgør retningen fra NOTERET 2026-11-07 (»1939's datoer uden punktum efter dagen får
> årsgrænser«). Måling 2026-11-20 i #409: 1.076 af 1.291 `uforanderlig` datopåstande fra 1939 har ingen eller for grove
> grænser, fordi 1939-importen aldrig kørte `derive_date_info`. Parserfejlene er rettet i #408 og #411.

- **Placering:** der er intet aktivt programmål (status 2026-11-22). #409 er en selvstændig, afgrænset dataoprydning
  uden for genimport-kæden, som godserne (#471), og ændrer ikke roadmappet. Adgangskravene:
  1. Roadmapmål: intet. Oprydning efter projektejerens beslutning.
  2. Værdikædeled: fortolkning af en eksisterende kildepåstand (bogens datotekst → datogrænser).
  3. Midlertidig legacy-afvikling af 1939-importens mangel; ingen ny udgaveprofil.
  4. Værdi: forsidens »på denne dag« og vielsesdatoerne bruger grænserne. En 1939-person uden grænser kommer aldrig
     med; søgning og sortering på dag bliver mulig.
  5. Færdigbevis: i prod har alle maskinelt læste påstande grænser lig parserens; én journalrække pr. påstand; 0
     bindinger brudt; 0 levende eller private personer berørt.
  6. Erstatter: ingen workflow; parseren er den samme, som nye udgaver allerede bruger.
  7. Review-budget: 1 Opus-runde på spec og plan, 1 Opus-runde på diffen før prod.
- **Skrivevej:** samme påstand; `date_raw` røres ikke; `date_min`, `date_max`, `date_qualifier` og `date_certainty`
  sættes til `derive_date_info(date_raw)`; `calendar` røres ikke. Journal i `paastand_korrektion` med grund
  `datolaesning-v1` og uden fortolkning, i ændringssæt, der kan fortrydes, som 6c-2's `linjeskift-v1`. Nye påstande
  pr. dato er fravalgt: de ville flytte konklusionen væk fra påstande med en gyldig binding (536 målt 20/11). Den
  eksisterende `red_ret_paastand` kræver en fortolkning, så skrivevejen kræver en ny `red_*`-funktion (DDL).
- **Omfang:** `uforanderlig` påstande med `date_raw`, citeret af 1939 alene, på afdøde, ikke-private personer, hvor
  parseren giver et sikkert resultat, der afviger fra det gemte.
- **Usikre læsninger (valg B):** datoer, parseren ikke kan læse sikkert (dagsintervaller, forkortede årsspænd,
  alternativ læsning, kirkedage; 18 målt 20/11), røres ikke. De beholder bogens tekst og samles i #409 til senere.
- **NOTERET (B13, 2026-12-01):** review-budgettet overskredet med én Opus-læsning: plan-opgave 2
  (`red_ret_datolaesning`, prod-DDL) fik et Opus-opgavereview ud over budgettets runde på hele diffen. Begrundelse:
  SECURITY DEFINER-skrivevej til prod; de øvrige opgavereviews kørte på Sonnet.

## BESLUTTET: en omtale med henvisning lægges ind under personens egen post (#541, 2026-11-30)

> Projektejeren 30/11. Spec: `docs/superpowers/specs/2026-11-30-samme-person-to-gange-design.md`. Undtagelse fra trin
> 6e §5.2 og §5.3 (uens værdier og uenighed inden for samme udgave står som hver sin linje).

- **Hvorfor:** når to fra slægten gifter sig, gentager hver post ægtefællens data med en henvisning (»(se nr. 114)«,
  »(se S. 69)«). Importen fulgte ikke henvisningen og oprettede en person for omtalen, som senere blev koblet med
  `samme_som`. Personsiden viste derfor navn, fødsel og død to gange i samme udgave.
- **Regel:** har personen præcis én egen post i udgaven (koordinat), vises et omtalefaktum ikke og indgår ikke i andre
  udgavers noter, når egen posts faktum af samme type dækker det. Begge skal være udgavens egne ord, ikke-tomme, ikke
  omstridte, uden andre udsagn og uden uopløst relativ dato. Datoer kræver samme fortolkede dato, og omtalens viste
  tekst skal være ens med eller stå i egen posts. Andre typer kræver ens værdi. Alt andet fra omtalen vises som i dag.
- **Navne (stramning, projektejeren 30/11, skærpet efter slutreview):** egen posts navn skal stå ordret i omtalens med
  ens versaler. Hvert ord i overskuddet skal være ægtefælle-formens tillæg: et af småordene (af, til, de, von, zu, der,
  født), en adelstitel, godset efter »til«, eller slægtsnavnet (`model.slaegtsnavn` eller efternavnet i udgavens egne
  fødenavne). Et ekstra fornavn, et tilnavn og en fremmed slægt efter »af«/»von« dækkes ikke. Den sidste ville give
  et falsk ✓. Målt 30/11 i prod: 10 af 11 dækkes.
- **Kendt rest (løst 3/12, se »Omtalens navn som note« nedenfor):** en rangtitel uden for adelstitlerne
  (»Geheimekonferensraad«) dækkes ikke. Omtalens kilde (ægtefællens post) falder bort fra en dækket linje. Det er acceptabelt, fordi teksten står i
  ægtefællens biografi.
- **Kaldenavn i parentes (projektejeren 2/12, restmåling):** står der et kaldenavn i parentes i egen posts navn
  (»Marie (Mimi) Sophie«, »Hinrich (Henrik) Carl«), dækker det også omtalens navn uden parentesen, enten uden
  kaldenavnet eller med kaldenavnet i stedet for ordet foran. Formerne udledes kun af egen posts navn, så en omtale med
  et kaldenavn, et ekstra fornavn eller en anden stavemåde, som egen post ikke har, vises stadig. Højst tre parenteser.
  Restmålingen 2/12 (`tools/maal-541-rest/maal.ts`, personsidens kode som anon mod prod) fandt 8 af 772 sammenlagte
  personer med to navnelinjer i samme udgave, alle i 1939-visningen; ingen andre enkeltværdi-typer står dobbelt på
  grund af to poster (4 viser hjemmedåb og fremstilling og 1 to floruit-spænd fra én post: to begivenheder, ikke en
  dublet). Reglen samler 2 og ændrer intet andet (hele visningen sammenlignet med main for alle 772). Tre skyldes
  OCR-læsefejlen »Dillev« (rettet i prod 3/12, §80).
- **Omtalens navn som note (projektejeren 3/12):** har personen præcis én egen post i udgaven, og står en omtale uden
  koordinat (ægtefælleomtale, 1939's oversigter) med et navn, egen post ikke dækker, vises omtalens navn som dæmpet
  note under egen posts navn (»DAA 1939 nævner hende også på s. 70: …«), ikke som et ligeværdigt andet navn. Intet
  skjules. Noten tæller stadig i den anden udgaves sammenligning, så dens »… skriver«/✓ er som før (I2 ovenfor: intet
  falsk ✓); det er forskellen fra #563's markerede poster. **Kun navn:** en anden dato, titel o.l. i omtalen står
  fortsat som egen linje. Målt 3/12 mod prod som anon: kun 373 og 558 ændres, og kun i 1939-visningen.
  **Tilbage:** 785 har ingen egen post i 1939 (kun tre omtaler); det løses, når genimporten følger »førnævnte«/»se nr.«.
- **Rodårsagen** (importen bør følge »(se nr. N)« og »(se S. N)«) er et separat genimport-spor (#541).

## BESLUTTET: godsernes fase 2 — en besiddelse er ejet, medejet eller i pant (#471, 2026-11-30)

**Projektejeren valgte** (30/11, efter et uafhængigt review med Fable), hvad fase 2 skal gøre med parenteserne i 1939's
ejerforhold (188 i prod 30/11; bogens fulde form står som citat på ejerforholdet siden fase 1). Beslutningen ændrer to
punkter i »godserne ryddes op i to niveauer« (2026-11-26) — se de sidste to punkter.

- **Læseren ser kun godsets navn og perioden.** Hændelser i parentesen (køb, salg, arv, pris, modpart, fx »solgt 1708
  paa hans vegne af Broderen … for 11.333 Rdlr.«) bliver ikke strukturerede data. De står i biografien og i citatet.
- **Årstal:** rene årstal (»1712–38«) bliver perioden. »købt/arvet/tiltraadt <år>« giver startåret og »solgt <år>«
  slutåret. Andre årstal (»udskilt 1909 af …«, »bygget af ham 1688«) giver ingen periode. Forslaget godkendes pr. række i
  et interaktivt ark som i fase 1.
- **»Besiddelser« (personsiden og godssidens ejerrække) er godser, personen har ejet, været medejer af eller haft i
  pant.** Pant tæller med: pantelen som Tønder og Tørning var reel rådighed i årtier. Forpagtning og leje er ikke
  besiddelser; forholdene bevares i data med egen rolle, men vises ikke. »Forlenet« afgøres pr. række i arket (kan være
  almindeligt adelsgods holdt som len).
- **Ændrer 2026-11-26, fase 2b »forlening, pant og leje vises for læseren«:** pant vises som en almindelig besiddelse;
  forpagtning og leje vises ikke nu.
- **Ændrer 2026-11-26, fase 2b »erhvervelsesmaade … sættes kun, hvor bogen siger det«:** den hardkodede »født/arvet«
  nulstilles til ukendt på alle ejerforhold og sættes ikke ud fra parentesen — hændelserne står i biografien, og ingen app
  viser feltet. Ingen evidens går tabt: værdien blev sat af importen, ikke af bogen.
- **Ændrer 2026-11-26, fase 2 »… eller godset (sted, andet navn)«:** sted og andet navn i parentesen (»Strø S.«,
  »senere Ditlevslyst«) flyttes til fase 3 sammen med navneformerne; indtil da står de kun i citatet.
- **Ændrer 2026-11-26, fase 2 »med originalen bevaret i rettelsesloggen (mønster B12)«:** rettelsen af et ejerforholds
  rolle og periode er en ny påstand og en ny konklusion (invariant 1, som `red_edit_oplysning`). Den importerede påstand
  bevares. Begrundelse: bogen er ikke fejllæst, importen fortolkede den forkert (review 30/11). Ejerformen er selve
  rollen (`ejer`, `medejer`, `panthaver`, `forpagter`, `lejer`), så den er kildebundet i påstanden.
- **Forsidens »nævnt i bogen« følger besiddelsesreglen (projektejeren 2026-11-30, valg B):** en persons godsforhold
  tæller kun som omtale, når rollen er en besiddelse (ejer, medejer, panthaver); embeder (organisation) tæller som før.
  En person, hvis eneste godsforhold er forpagtning eller leje, tæller kun som nævnt, hvis personen har andre spor i
  bogen. Fravalgt: at lade forsiden tælle al omtale (A). Mobilen bygger ingen »nævnt«-kort.
- **Samme ejerperiode fra to udgaver vises én gang (projektejeren 2026-11-30, valg B).** Generalprøven viste 66 nye
  synlige dobbeltlinjer på godssiderne, fordi 1939-linjer, der før var skjult uden årstal, får årstal (»1708« ved
  siden af 2018-20's »1708-†«). Indtil fase 3's udgavemærke viser godssiden og personsiden kun den mest fuldstændige
  linje, når samme ejer har to forenelige linjer: et fælles startår eller slutår, og intet, der modsiger hinanden
  (»1708« og »1708-†«; »–1643« og »1628-1643«). Uenige slutår vises begge (Wittenberg »1712–38« mod »1712-1744«:
  bogens to bud skjules ikke, invariant 7). Begge står i databasen (`skjulteSammePeriode` i
  `packages/core/src/ejerraekke.ts`; R-målingen spejler den). Tilbage efter generalprøven: 11 linjepar, hvor
  udgaverne er uenige (fx Glasau 1689 mod 1687-†, Wittenberg); de vises begge.
  Fravalgt: at køre uden (A) og at vente på fase 3 (C).
- **Planen godkendt af projektejeren 2026-11-30:** `tools/godser-471/plan_fase2.json` sha256
  `c81695ac38fe37596b3a52e23613fd56b440431affc0c5dfc25f7e4f45b323af` (låst som `PLAN_GODKENDT_SHA256` i
  `R/godser-fase2.R`), bygget af svarfilen `svar_fase2.json` (sha256 `a3b6d097…cd6768f`, 195 svar; Tovskov uden
  periode efter projektejerens rettelse, »købt før 1476«) og forslaget `plan_fase2.forslag.json` (`c290e989…31dd11`),
  genereret fra en læsekopi af prod 2026-11-30, hvis `kilde_hash` (estate, relation, fase2) var lig prods. Planen:
  119 rettelser (110 med periode, 9 kun rolle; ejer 106, medejer 6, panthaver 5, forpagter 2) og nulstilling af erhvervelsesmåden
  på 795 ejerforhold. Carnin (»til leje«), Bibow (»pantegods«) og Holm (»forpagtet 1421«) forbliver ejer efter
  projektejerens valg.
- Spec: `docs/superpowers/specs/2026-11-30-godser-471-fase2-design.md`.

## BESLUTTET: en ingifts navn står som »Fornavne« + »Fødenavn« på personsiden (#537, 2026-11-30)

> Projektejeren 30/11 (variant B; afløser profil-delen af #401 løsning A nedenfor). Spec:
> `docs/superpowers/specs/2026-11-30-fornavne-foedenavn-design.md`.

- **Fødenavn-linjen skjules ikke længere.** Ender en ingifts navn på fødenavnet (»Anna Hansen« + »Hansen«), vises
  navnet som »Fornavne: Anna« og fødenavnet i egen række. Data røres ikke; navne-påstanden forbliver hel (invariant 1).
- **Kun i en visning, der også viser fødenavnet:** navnet deles kun, når hver visning, det står i, viser ét og samme
  fødenavn (samme udgave plus fødenavne uden udgave; et navn uden udgave kræver et fødenavn uden udgave, og at alle
  fødenavne er samme navn). En anden udgaves navn låner aldrig fødenavnet — ellers ville pigenavnet blive tilskrevet en udgave,
  der ikke skriver det. Kræver entydigt, ikke-omstridt navn og fødenavne, der alle er samme navn; deles ikke, hvis
  resten ender på et partikelord (»Anna von«).
- **Sammenligningen er udelt:** »✓ også i …«, »… skriver: …« og »Kun i …« sammenligner de hele navne som før;
  opdelingen er ren visning (`UdgaveFaktaLinje.fornavne`). Så kan den hverken give et falsk ✓ eller en ny uenighed.
- **Fornavnene tages fra det rensede navn (preview-fund 30/11, projektejeren valgte B):** udgavevisningen viser
  bogens egen påstand (»Anna komtesse Hansen«), også når redaktørens valgte navn er renset for titlen (#521,
  »Anna Hansen«, uden udgavekilde). Hos 105 af de 108 med fødenavn ville en deling af bogens tekst lade titlen stå
  (»Fornavne: Detlef lensgreve«). Derfor tages fornavnene fra det valgte navn, og bogens tekst står lige under
  (»DAA 2018-20 skriver: Anna komtesse Hansen«, `UdgaveFaktaLinje.bogensNavn`), så bogens ord ikke forsvinder.
  Sammenligningen bruger stadig bogens tekst. Er det valgte navn netop bogens fornavne (»Detlef« mod »Detlef de
  Reventlou«), deles bogens tekst uden ekstra linje.
- **Født i slægten (projektejeren 30/11, variant A):** ingen deling og ingen Fødenavn-række — slægtsnavnet kommer fra
  linjen, aldrig fra et fødenavn. #521 gav 11 rækker født i slægten et fødenavn (178 fik »de Reventlou«, navnet han blev
  adlet med; rettet i data). Konsekvens: deres navnelinje viser bogens tekst som i dag (titlen kan stå i »Fornavne«; eget issue).
- **Udfyldning af manglende fødenavne** (108 af ca. 740 ingifte har ét, 30/11) er ikke en del af dette; den kræver
  bogen eller redaktøren (flerordede efternavne kan ikke udledes sikkert af navnet).

## BESLUTTET: titlen tages ud af navnet (2026-11-28)

**Projektejeren valgte** (28/11; spec `docs/superpowers/specs/2026-11-28-titel-ud-af-navn-design.md`) valg B: titel og
fødenavn bliver egne, kildebundne oplysninger, og personens navn står uden titel. De gamle navnepåstande bevares (kun
konklusionen flyttes til den nye påstand).

- **Ingen undtagelse for tyske grene efter 1919.** Det ophæver forbeholdet fra 2026-10-03.
- **En titel i navnet er personens egen.** Ægteskabstitel-reglen fra 2026-11-27 (hustruen får mandens titel i feminin
  form) fjernes; en gift kvinde viser sin egen titel.
- **Ingiftes egen del viser fødenavnet** (`Model.foedenavne`, klientindeks person til fødenavn).
- **Redaktørlisten** (skrives ikke automatisk): titel først eller sidst, komma i navnet, flere titelord,
  rigsfriherre/fürst/hertug/prins, eksisterende anden titel eller fødenavn, mulig ægteskabstitel og »til <gods>« (22 navne målt
  28/11; godser hører under godsarbejdet, jf. 2026-10-03).
- **Dataløb:** runbook `docs/runbooks/2026-11-28-titel-ud-af-navn.sql` under særskilt prod-ja (prøvekørsel først, ét
  ændringssæt, kan fortrydes). Ingen DDL og ingen nye grants.

## BESLUTTET: personsidens statuslinje, titlen følger navnet og skilsmisse vises (2026-11-27)

**Projektejeren valgte** (26-27/11; spec `docs/superpowers/specs/2026-11-27-personside-navnevisning-design.md`): H1 er
brugsformen, og **én statuslinje** under den erstatter både titellinjen og blokken »I Aarbogen«.

- **Statuslinjen** viser algoritmens hof-/rangtitel forrest og derefter adelstitlen i stamtavlens partikelform med
  linjens adelsnavn (»Kammerherre, greve af Reventlow«). **Kun for nu:** kvinders egne titler (hof-/rangtitler) er
  ikke med og noteres i issue #424.
- **Titlen følger navnet.** Et sted, der viser fødenavnet, viser fødselstitlen: træets kort bruger personens egen titel
  (Beke er »Komtesse«, ikke lensgrevinde). Ægteskabets titel står kun sammen med »gift … af …«.
- **Titel gennem ægteskab er en regel, ikke et faktum:** hustruen får mandens adelstitel i feminin form; mand uden
  adelstitel, skilt eller ukendt ægteskab giver ingen. **Fail-closed:** fejler skilsmisseopslaget, vises ingen gift-del
  og ingen overtaget ægtefælle-titel (opslaget giver `null`, ikke `{}`) — en skilt kvinde må aldrig fremstå som gift
  på grund af en opslagsfejl.
- **Skilsmisse vises, hvor ægteskabet vises**, i bogens form »…, skilt <dato>«: personsiden (hel dato), træet
  (»⚭ X, skilt«) og præsenslisten (kun året; en skilt ægtefælle er hverken enke eller efterlevende). Etiketten »Navn«
  i fakta hedder nu »Fornavne«.
- **Ingen DDL og ingen nye grants.** Skilsmisserne hentes én gang i modellen (`Model.skilsmisser`) af eksisterende
  fakta; web og mobil følger med (paritet).
- **To dataløb i prod, hver med egen godkendelse** (prøvekørsel først, ét ændringssæt, kan fortrydes, backup, output
  kun antal): (1) køn for ingifte efter regel, (2) skilsmissedatoer i 20 familier (kun entydige fund; resten på
  redaktørlisten). Kan køres før eller efter merge; uden dem mangler »gift …« for de berørte, og »skilt« står uden dato.
- **Ikke med:** Titulatur-rækken (hører under genimport-styringen) og søgning på gift navn.

## BESLUTTET: godserne ryddes op i to niveauer — majorat og gård (#471, 2026-11-26)

**Projektejeren valgte** (afgørelsesark v3, uafhængigt review med Fable undervejs) en oprydning af `estate` i tre faser.
Anledning: 430 gods-rækker, hvor importen lavede en ny række for hver formulering (get-or-create på eksakt navn) og
1939-importen lagde ejerens årstal/hændelse i selve navnet (»Wittenberg (1779)«; 9 Wittenberg-rækker).

- **0 — Sammenlæg koblingerne, slet ikke rækkerne straks.** Ejerforhold, billeder og hændelser flyttes (UPDATE, ikke
  slet+opret; 46 `haendelse` peger på ejerforhold) til den overlevende række. Den tømte række skjules med henvisning til
  den nye (gamle `/besiddelse/<id>`, mobilens `/estate/<id>`, feednøglen `gods:<id>` sender videre) og slettes først
  efter en frist. Rækker, som slettede ejerforhold i `change_event` peger på, overlever (fortrydelse). Begrundelse: en
  gods-række er en navnestreng, ikke en bogpost (1939 genbrugte selv rækker ved ens navn) — derfor ikke `samme_som`
  som for personer (2026-07-02).
- **1 — To niveauer.** Grevskab, baroni og stamhus er **majorater**: en ejerskabsform, der dækker flere gårde.
  Majoratet og gården er hver sin række (`estate.slags` fra et kontrolleret ordforråd, invariant 9), forbundet med en
  relation »hører under« (gård → majorat, med periode). Bogens ejerforhold til »grevskabet X« peger på majoratet.
  Varianter af samme majorat eller samme gård lægges sammen; navneskift (Christiansborg → Christianssæde 1741) er samme
  majorat. Art og »hører under« sættes **redaktionelt pr. gruppe i et ark** ud fra bogens ord — ikke det automatiske
  gæt ud fra navnet, som 2026-11-13 fravalgte. »Hører under« registreres kun, hvor bogen selv siger det; en fuld
  fortegnelse er senere. »X med Y, Z« giver **et ejerforhold til hver gård** (manglende gårde oprettes); landsbyer og
  »sammen med broderen« er ikke gårde. Billeder af bygninger flyttes til gården; billedmanifestet
  (`billeder_2018_20.py`) opdateres i samme skridt.
- **2 — Parentesen er en importfejl og rettes som én.** Indholdet flyttes til ejerforholdet (periode, hændelse,
  forlening/pant/leje/medeje) eller godset (sted, andet navn) med originalen bevaret i rettelsesloggen (mønster B12),
  og bogens fulde navneform sættes som citat (`citation.citat_tekst`) på det enkelte ejerforhold. **2b:** de 749
  ejerforholds `erhvervelsesmaade` (»født/arvet« hardkodet ved import) nulstilles til ukendt og sættes kun, hvor bogen
  siger det; forlening, pant og leje vises for læseren (kræver web + mobil, der i dag filtrerer på `rolle='ejer'`).
- **3 — Navnet** er den nyeste udgaves stavemåde; kun-1939-godser beholder 1939's form (ingen automatisk aa→å — tyske
  godser). Majoratet beholder formordet (»Grevskabet Christianssæde«), gården ikke. Alle andre former gemmes og gøres
  søgbare. **Præciseret 2026-11-27 (projektejeren: »det skal bare være godset«):** sidens navn er kun godsets eget navn —
  parenteser (år, hændelse, sogn, andet navn), »til …« og stedstilføjelser »ved …«/»i …« fjernes (»Aschau ved Altenhof«
  → »Aschau«, »Bøgskov i Sundeved« → »Bøgskov«); bogens fulde tekst står som citat ved ejerforholdene. Giver det to sider
  samme navn og slags, afviser fletningen planen, indtil projektejeren har afgjort, om det er samme gods. En række uden
  ejerforhold beholder bogens navn (navnet kan ikke gemmes som citat). **Navnesammenfald (projektejeren 2026-11-29):** ville
  to forskellige godser få samme navn, får begge et sted i parentes (»Gottesgabe (Lolland)«, »Gottesgabe (Nordfrisland)«);
  ellers gælder »kun godset«.
- **Ikke et gods (2026-11-28).** Nævner bogen intet gods (»Forlening af Preetz Kloster (1399)«, »Skænkede … bortgivet,
  ikke i eje«), får rækken `estate.slags = 'ikke_gods'` (femte kode i ordforrådet `estate_slags`, mærkat »Ikke et gods«).
  Rækken og ejerforholdene bliver i databasen til fase 2; læseren ser den ikke i liste, søgning, forside, kort eller på
  personsiden (et direkte link virker), mens redaktionen ser den. Den kan ikke lægges sammen, være mål for en kopi eller
  flytning, eller indgå i »hører under« — databasen afviser det (`ESTATE_IKKE_GODS`).
- **Afgørelsesarket** er et lokalt, interaktivt HTML-ark (valg i arket, autosave, eksport af svar-JSON);
  `tools/godser-471/forslag.py --flet` bygger planen fail-closed. **Godkendt af projektejeren 2026-11-29:**
  `tools/godser-471/plan.json` sha256 `725cb75a5ffa0f8f3de901a274a257b8f14b1969c706be1f510cb9b1c3de419a` (låst som
  `PLAN_GODKENDT_SHA256` i `R/godser-fase1.R`), bygget af svarfilen `tools/godser-471/svar.json` (sha256
  `d94f0c7e…932e7a`, 110 svar), forslaget `plan.forslag.json` (`44bb1a0a…1f702f`) og `faste-rettelser.json`
  (`ff77889e…aa0bbd`: ejerforhold 487 til Gottesgabe ved Egernførde; 6 »hører under« for grevskabet Christianssæde og
  stamhuset Frisenvold). Planen: 179 sammenlægninger, 20 nye gårde, 46 kopier, 251 navn/slags, 12 »hører under»,
  4 flytninger; prøvekørt på en verificeret prod-kopi (ejerforhold 749 → 795, billeder 12 uændret, 0 relationer på
  sammenlagte rækker, alle 316 berørte ejerforhold med citat).
- **Fejlet opslag af gods→gods-relationer (projektejeren 2026-11-29).** Kan appen ikke hente `sammenlagt_i`/`hører_under`,
  vises en fejl med »Prøv igen« (web: besiddelsessiderne; mobil: indlæsningen), ikke listen »som før oprydningen«: efter
  datakørslen ville de 179 tomme dublet-skaller ellers stå som ekstra godser. Kortet viser i så fald ingen godsnåle.
- **Fase 1 i prod 2026-11-29** (`database-current-state.md` §61). Reviewets udskudte rester (samtidighed i
  redaktør-RPC'erne, forhåndstjek ved »hører under« mellem dublet og overlevende, kreds-paritet web/mobil, manglende
  dblink-test) står som tjekliste i #529. De ramte ikke prod-kørslen, som låste `estate` og `relation`.
- **Koblingsvagt uden for `relation` (#529, projektejeren 2026-11-30).** Narrativ, faktum, note, beskrivelse,
  tekstomtale, fortælling og hændelse på et gods går gennem `trg_estate_kobling_vagt`: den låser godset (FOR SHARE) og
  afviser en kobling til en sammenlagt række (`ESTATE_ER_SAMMENLAGT`), så en samtidig kobling ikke kan ende på en skjult
  række under en sammenlægning. Valgt frem for en kendt rest. Vagten rammer også fortryd og indlæsning. Undtagelse
  (projektejeren 30/11): et link i en narrativ eller note til en sammenlagt række afvises ikke; tekstomtalen flyttes til
  den overlevende, og teksten bevares ordret. Ellers kunne et ufarligt gammelt link spærre en hel biografi, og at blot
  undtage tekstomtalerne ville tælle linket på den skjulte række. Samtidig: sammenlægningen låser
  også målet skrivende (FOR NO KEY UPDATE); kopi af ejerforhold og »hører under« tager en transaktionslås pr.
  kombination (`daa-gods-kopi:<ejer>:<gods>`, `daa-gods-hoerer-under:<gård>:<majorat>`) og beholder delte rækkelåse,
  fordi en skrivende lås på en gård gav baglås mod sammenlægningens omskrivning af en hører_under. En kreds i
  `sammenlagt_i` er ingen sammenlægning i både web og mobil (`estateKanonisk` i `@daa/core`).
- **4 — Samme ejer fra begge udgaver** (ca. 89 i prod i dag, ca. 158 efter sammenlægning) vises som to linjer mærket
  med udgave; at folde dem kræver en ny lighedsregel med eget gennemgangsark og er fravalgt nu.
- **5 — Dubletterne må ikke komme igen.** Et gods slås op på alle gemte navneformer, før et nyt oprettes; ukendte
  formuleringer går i en redaktørkø. Godser står ikke i genimport-programmets køreplan; det tages med i trin 7a
  (de 356 `person.estate`-fortolkninger i `private.interpretation` er ikke promoveret).
- **Faser:** 1 = navne, sammenlægning, art, »hører under«, billeder · 2 = parentes → ejerforhold, erhvervelsesmåde,
  visning af forlening/leje · 3 = udgavemærke på ejerlinjer, opslag i navneformer. Ingen formulering må forsvinde
  undervejs: fase 1 sætter bogens fulde navneform som citat på hvert ejerforhold, der flyttes eller hvis gods omdøbes,
  i samme skridt; fase 2 udleder periode, hændelse og art af den.

## BESLUTTET: redaktøren kan rette »levende« begge veje; afdød-retningen kræver bekræftelse (#397 R37P11-2, 2026-11-26)

**Projektejeren valgte** (26/11) »begge veje, med advarsel«. Før kunne `levende` kun vælges i »Opret person«
(`red_opret_person` opretter skjult, `privat=true`); bagefter skrev kun indlæserne feltet. Målt på prod-kopien 24/11:
73 levende, 1.729 afdøde.

- **Ny `red_set_levende(bigint,boolean)`** med samme protokol som `red_set_privat`: rollegate, ukendt id afvises før
  ændringssættet, samme_som-låsen før personrækken (gruppens synlighed afhænger af medlemmernes `levende`, #415), eget
  ændringssæt, fortrydelig. NULL afvises (`22023 LEVENDE_UGYLDIG`). Kun `authenticated` får EXECUTE (redaktionens
  allow-liste); anon aldrig.
- **Web:** knappen »Levende« under »Privat«. Afdød → levende (skjuler) sendes straks; levende → afdød viser først en
  advarsel om, at personen bliver synlig for gæster (eller forbliver skjult, hvis den er privat), og kræver »Ja«.
- **Fravalgt:** kun skjul-retningen (et dødsfald kunne ikke registreres i appen) og at vente til efter POC.
- **Uændret værdi afvises** (`LEVENDE_UAENDRET`), og web opdaterer knapperne »Levende« og »Privat« efter en direkte
  ændring (Opus-review 26/11: personlisten hentes kun én gang, så knappen viste den gamle tilstand; et nyt klik gav et
  tomt ændringssæt, hvis fortrydelse intet gjorde, mens personen forblev offentlig).
- **Følger, accepteret:** en person sat til afdød kan slettes med den fortrydelige sletning (reglen følger den aktuelle
  status). Biografier følger deres egen publicering (`levende` indgår i publiceringstilstanden), så advarslen siger
  »kan blive synlige«.
- **Kendte rester (lave, arvet fra `red_set_privat`):** `red_fortryd_change_set` tager kun samme_som-låsen ved
  identitetsrelationer, så fortryd af en levende-/privat-ændring kan i sjældne tilfælde give 40P01 mod en samtidig
  ændring af en samme_som-partner (Postgres afbryder den ene; intet tab). `change_set.subjekt_synlighed` fryses før
  ændringen; ingen klient læser den i dag.
- **Ikke med:** mobilens redaktion (dev-only) får knappen med mobil-pariteten.

## BESLUTTET: linjens adelsnavn giver bogens formelle navneform (2026-11-26)

**Projektejeren valgte** (25-26/11, plan `docs/superpowers/plans/2026-11-26-linjernes-adelsnavn.md`): personsiden viser
ud over brugsformen bogens formelle form, »Johan Martin greve af Reventlow« (V) og »Friedrich greve de Reventlou« (IV).
Lister, træ, søgning og overskrift er uændrede.

- **Partiklen og stavemåden følger linjen, titelordet følger personen.** Målt i 2018-20: IV skrives `{titel} de
  Reventlou` (42 forekomster), V `{titel} af Reventlow` (58, også »lensgreve af Reventlow«); krydshenvisninger bruger
  personens egen linjes form.
- **Linjens regel er et faktum på `lineage`** (faktatype `adelsnavn`, værdi »af Reventlow«) med påstand, kilde og
  konklusion (invariant 1-3; `lineage`-kommentaren i `schema.sql` forudså det). Ingen ny tabel, ingen cache-kolonne,
  ingen nye grants: anon læser fakta på linjer via `entitet_offentlig`. Kilden er fritekst, fordi `red_upsert_fakta`
  sætter `source_id` NULL (jf. #389).
- **Kilderne.** IV: s. 164, »1767 (14. dec.) ophøjet i lensgrevelig stand med navnet de Reventlou«. V: s. 202,
  »fik 1692 (8. nov.) bevilling på, at alle hans sønner og descendenter på sværdsiden er grever med navnet af
  Reventlow«. Bogens »af« i V er altså bevillingens ord for efterkommerne, ikke patentet fra 1673 (»med navnet de
  Reventlow«, primogenitur), som gjaldt stifteren.
- **Ingen form** uden adelstitel (samme lukkede liste som præsenslisten, nu i `@daa/core`), uden regel, ved
  modstridende linjer og **for linjens stifter**: Conrad (V) førte »de Reventlow« efter sit eget patent; Detlef (IV) får
  heller ingen, selv om reglen ville ramme rigtigt — stifternes form hører til en senere `navneform`.
- **Linjen findes via id, aldrig koden.** Udgaverne nummererer linjerne forskelligt: 1939 »IV« er lineage 5
  (grevelige 1673), 1939 »V« lineage 4. Web og mobil (efter #494) går begge via stamtavle-skemaets kanoniske
  kortlægning (`model.lineage`), så 1939-rækker får samme regel som deres 2018-20-linje.
- **Søgning:** ingen ændring. Navne indeholder ikke »Reventlou«; søgefladens »Mente du …?«/»Andre stavemåder« dækker
  stavemåden, og foldningen holder bevidst de to adskilt.
- *Fravalgt:* patentets ordlyd som linjens regel (ville give »Johan Martin greve de Reventlow«, som bogen ikke bruger);
  én påstand pr. forekomst i bogens overskrifter (redaktionel vane i 2018-20, ville give falsk uenighed mod 1939); en
  cache-kolonne.
- **Udskudt:** tyske former (projektejeren: V primært »Graf zu«, IV primært »Graf von«; afventer evt. tysk udgave af
  siden), person-faktatypen `navneform` til undtagelser (stifterne, von Reventlow-Criminil, von Hardenberg-Reventlow,
  enkelte »von Reventlou«), ingifte via ægtefællens linje (»Margarethe lensgrevinde de Reventlou«), oprydning af de 138
  navne-påstande med titelord, udtræk i prompten (kontraktfrys).

## BESLUTTET: en slettet persons id må blive stående i maskinens identitetskandidater (#397 R37C2-2, 2026-11-26)

**Projektejeren valgte** (26/11, efter læse-kun-måling på prod-kopien 24/11) at »Slet helt« ikke fjerner eller
omskriver andre rækkers henvisning til den slettede persons id i `private.source_persona_identity_candidate.basis`
(`member_scores[].person_id`, `cluster_members`). Rækker, hvor personen selv er `candidate_person_id`, slettes stadig.

- **Ingen persondata.** `basis` rummer kun person-id'er, scorer, ja/nej-felter og faste etiketter: alle 24.031
  strengværdier matcher `^[a-z_]+$` (`name`, `birth`, `mention` …), og generatoren
  (`packages/identity-candidates/src/rank.ts`) kan ikke skrive andet. Når personrækken er væk, peger id'et på ingenting.
- **Allerede afprøvet.** 3.815 af 5.426 kandidatrækker nævner en anden person end deres egen (760 personer, median 2
  rækker, højst 28); 2 af de nævnte personer er allerede slettet (18/11), uden følger.
- **Fravalgt:** at slette de berørte rækker (ændrer andre personers kandidatsæt og publiceringskontrollens udfald i
  `private.publication_control_outcome`) og at nulstille id'et (bryder tabellens uforanderlighed og kørslens
  `candidates_sha256`).
- **Følge:** kontrollisten i »Slet helt« viser grunden `id_henvisning` som oplysning (»bliver stående, ingen
  persondata«), ikke som noget redaktøren skal rette.

## BESLUTTET: personsidens fakta tjekker hver binding én gang; id-loftet gælder kun kald gennem REST-API'et (#397 ceremoni 3, 2026-11-25)

**Projektejeren valgte** (25/11, efter læse-kun-måling i prod: værste personside ~0,6 s af anon-loftets 3 s) at rette
`public_person_facts` i ceremoni 3 sammen med R37C2-1's blok, og at id-loftet kun gælder REST-kald.

- **Y13 / A×B.** Publiceringsgaten (`person_daa_narrative_publication_allowed`, ~9 ms pr. kald i prod) blev kaldt for
  hver kombination af påstandsrække og binding, når planneren valgte den form (prod-kopien 24/11: 66 kald for 11
  rækker × 6 bindinger). Nu beregnes gate og etiketter én gang pr. binding (MATERIALIZED CTE, gaten i select-listen, så
  planneren ikke kan lægge den på scanningen af alle narrativer). Rækkerne er uændrede for alle personer, som gæst og
  som redaktør. Gatens krop og narrative-politikken er ikke rørt (#152-kontrakten).
- **Y4.** Ankervisningen slås op pr. occurrence i stedet for at bygges helt pr. binding (~3 ms i dag, vokser med antal
  udgaver). `public_family_sources` er ikke ændret (27-34 ms i prod).
- **Loft kun via REST (undtagelse fra CLAUDE.md's input-regel).** Højst 20 id'er pr. kald (4× den største
  samme_som-gruppe, 5 personer), men kun når PostgREST har sat `request.jwt.claims`/`request.method` — det gør den i
  hver forespørgsel, og en klient kan ikke fjerne dem. Grund: seks interne ceremoni- og målescripts (bl.a.
  `identitet_ceremoni.sql`, `record_persona_ceremoni.sql`, begge i CI) hasher læserens visning for alle offentlige
  personer i ét psql-kald som anon. Fravalgt: fast loft + opdeling af de seks scripts (rører afsluttede ceremonier) og
  intet loft (anon's 3 s-timeout begrænser kun tiden, ikke klientens id-liste). **Efterprøvet i prod 2026-11-25** efter
  apply: anon-REST-kald med 1 id → HTTP 200 (11 rækker for 402, som før); med 21 id'er → HTTP 400
  `22023 PUBLIC_PERSON_FACTS_FOR_MANGE_ID`. Prods PostgREST sætter altså markørerne.

## BESLUTTET: s.å./s.m./s.d. oversættes også, når datofeltet står inde i teksten (afgørelse 13, del 2, 2026-11-25)

**Projektejeren valgte** (#478; ønsket 2026-11-24, dom 2026-11-25: »alle 24 er korrekte«) at oversættelsen af bogens
»s.å.«, »s.m.« og »s.d.« bruger samme regel som visningen: et datofelt, der står ordret et vilkårligt sted i teksten, er
en gentagelse og intet selvstændigt led, så teksten oversættes for sig — fx »døbt 18. aug. s.å. i Vesterborg Kirke« →
»døbt 18. aug. 1866 i Vesterborg Kirke«. Før gjaldt det kun, når teksten sluttede med datofeltet (afgørelse 13,
2026-11-12).

- **Kun fakta, kun på skærmen.** Oversættelsen sker i `@daa/core` (`oploser` i `editionFacts.ts`), når fakta-sektionen
  bygges: kun dåb (ud fra fødslen) og begravelse (ud fra døden). Biografiteksten (narrativ) vises ordret som i årbogen,
  og databasen ændres ikke — bogens ord, også forkortelserne, står urørt i påstandene. Titler, dekorationer og død
  oversættes stadig ikke.
- **Værnene består:** usikker reference, flere/omstridte referencer, forkortelser ≠ datoer, ikke før referencen, ingen
  ugyldig kalenderdato. Et nøgent »s.d.« i datofeltet tæller nu som stående i teksten; kæden af datoer i teksten
  (»bisat 5. april s.å. og begravet s.d.« = bisættelsens dag) stopper stadig oversættelsen, når den giver en anden dag
  end dødsdagen (`oploesRelativDato`).
- **Målt** på en prod-kopi verificeret identisk med prod: 273 → 297 oversættelser (+17 dåb, +7 begravelser), 0 nye eller
  ændrede »✓ også«, intet andet ændret (`laeserflade-6e1-maaling.md` »Genmåling #478«). Projektejeren har set alle 24.

## BESLUTTET: billedtypen (media.slags) beskriver kun motivet og er en kontrolleret ordliste (2026-11-25)

**Projektejeren valgte** »kun motiv«: `media.slags` siger, hvad billedet viser (portræt, våben, segl, medalje, gods,
dokument); teknikken (maleri, fotografi) er medie-faktummet `teknik`. Før blandede feltet motiv og teknik, så bogens
portrætter stod som `portræt`, `maleri` eller `foto` efter billedtekstens ordlyd. Invariant 9.

- **Ordlisten** er `vocab` (scheme `media_slags`) og `MEDIA_SLAGS` i `@daa/core`; db-verify og en core-test låser dem til
  samme seks koder. Et nyt motiv = en vocab-række + én linje kode.
- **Håndhævelse:** `trg_media_slags` afviser ukendte værdier (23514 `MEDIA_SLAGS_UKENDT`), men **oversætter** de fire
  gamle (`maleri`/`foto`/`portraet` → `portræt`, `scanning` → `våben`), fordi fortryd skriver hele den gamle række tilbage
  og 132 historiske medie-hændelser bærer dem. Uden oversættelse kunne de ikke fortrydes.
- **Dataflytning:** de 56 billeder, projektejeren godkendte på et ark (`R/media-slags-flytning.R`), via redaktørens RPC'er.
  Teknik gemmes kun, hvor bogen selv siger den (»Malet af …« → Maleri 45, »Foto: …« → Fotografi 3); de 6 ældre uploads
  får ingen, fordi `foto` dér var brugt løst.
- **Rækkefølge i prod:** klient (tåler begge tilstande) → dataflytning → DDL-blok `media-slags-ordliste` (stopper, hvis
  en gammel værdi står tilbage) → oprydning af `PORTRAIT_SLAGS`.

## BESLUTTET: personsletningens kontrolliste søger bredere, rene id-tal står for sig, og gruppen låses (#397 ceremoni 2, 2026-11-25)

> Projektejeren 25/11, efter forklaring:
> - **P9:** den virkningsløse `set_config('statement_timeout','30s',true)` i `red_slet_person_helt` fjernes. Loftet er
>   redaktørens 8 s; 8 s-backloggen for store profiler består (målt: se nedenfor).
> - **P10:** søgningen er lige så bred som før (sikkerhedsnettet mister intet), men hvert fund får én grund:
>   `fritekst` (personens navn) eller `kun_id` (kun personens eller en families id som tal). Web viser `kun_id`-fundene
>   i en særskilt, sammenklappet gruppe med ét ærligt mærkat (projektejeren 25/11): »ofte et årstal, sidetal eller en
>   anden talværdi i kildedata«. Målt: for den største profil er 3.799 af 3.829 fund rene tal, næsten alle i de interne
>   kildedatatabeller (`private.*`, JSON).
> - **Rettet samme dag (ceremoni 2b, projektejeren 25/11):** påstanden »ægte henvisninger fanges i forvejen af sletningens
>   egne regler« holdt ikke. Målt i prod-kopien: for én af de tre største profiler stod 8 identitetskandidater med
>   personens id (`candidate_person_id`), som sletningen ikke fjerner, i den sammenklappede gruppe; ca. 140 andre
>   nøgletræf var familie-id'er, der tilfældigt matchede. Nu får personens eget id under en nøgle med »person« i navnet
>   grunden `id_henvisning` og vises åbent; resten forbliver `kun_id`.
> - **P3:** historier, beskrivelser og andres påstande og citater kommer på kontrollisten, søgt for navn **og** id-tal
>   som resten (projektejerens valg; rene tal havner under `kun_id`). Et andet navn end det aktuelle (fx et pigenavn)
>   fanges stadig ikke.
> - **R37P11-3:** reglen består: en ikke-offentlig samme_som-knude blokerer »Slet helt«. Dialogen viser vejen (fjern
>   koblingerne under »Samme person«). `red_slet_person` låser nu hele samme_som-gruppen, så et medlem ikke kan gøres
>   privat mellem tjekket og sletningen, og `red_set_privat` tager samme_som-låsen først (samme protokol; ellers kunne
>   de to vente på hinanden via floruit-triggeren, fund fra review). Andre skrivere af `privat`/`levende`/`staged`
>   (import og promotion) tager ikke låsen; et kapløb dér ender højst i en dødlås, der afvises (kendt rest).
> - **R37P11-1:** »Slettede personer« tilbyder »Fortryd alligevel« ved konflikt og henter 100 ad gangen op til 500.
>   Påstanden »bliver en fortrydelse selv fortrudt, er personen væk« holder ikke: et fortrydelsessæt har ingen events, så
>   en fortrydelse af den er en no-op (test `r37p11_1_fortryd_af_fortryd`). Den tavse no-op, der melder succes, er
>   registreret som **R37C2-1** i #397.
> - **P4** var allerede lukket af P1+P2-rettelsen 20/11 (b4e27c73): historikken for familier i Fam_c dækkes (test
>   `p4_tidligere_familierelation`).
> - **Målt på stand-in (prod-dump 24/11, varmt, efter ANALYZE):** uændret tid. Den største profil, der kan slettes:
>   forhåndsvisning 2,0 → 2,1 s, sletning 5,0 → 4,9 s. Den største profil i alt (blokeret i dag): forhåndsvisning
>   4,7 → 4,4 s; den er i forvejen tættest på 8 s-loftet. Stand-in-tid er ikke prod-tid.
> - Forhåndsvisningens hash ændres: åbne forhåndsvisninger afvises med `PURGE_PREVIEW_AENDRET` og hentes igen.

## BESLUTTET: en dato, der står ordret inde i teksten, vises kun én gang (afgørelse 13 revideret, 2026-11-24)

**Projektejeren valgte** at læsersiden ikke gentager datofeltet, når det står ordret et vilkårligt sted i teksten —
ikke kun, når teksten slutter med det (afgørelse 13, 2026-11-12, `docs/evidensbaseret-genimport/laeserflade-6e1-maaling.md`).
Anledning: person 406 viste »Født: 25. april 1861 på Pederstrup, 25. april 1861«; 113 fakta i prod viste datoen to gange.

- **Gælder kun visningen** (`factValue` i `packages/core/src/personFacts.ts`). Værnene består: et rent årstal tæller ikke
  (kan være et tilfælde), ordgrænse før datoen, og efter datoen kun mellemrum, . , ; : eller tekstens slutning — »?« og
  parenteser bærer betydning (»døbt 21. april 1644?« + »21. april 1644« vises begge).
- **Oversættelsen af s.å./s.m./s.d. var uændret** (`datoErDobbelt`, »slutter med«), så de 273 målte oversættelser stod.
  Den bredere regel blev taget i brug for oversættelsen 2026-11-25 (#478, se ovenfor).
- Ingen data ændres; web og mobil får det gennem `@daa/core`.

## BESLUTTET: leveårene ved navnet er den nyeste udgaves udsagn, med bogens forbehold (2026-11-24)

> Projektejeren 24/11 om Siwert (id 97): »* 1500« stod ved navnet, men kun DAA 1939 skriver »o. 1500«; 2018-20 skriver
> »Nævnt (-1523-1569-)« og »† efter 1575«. Valgt: variant A (floruit vises stadig ikke, når der er en livsdato).

- **Én udgaves udsagn.** Når samme person står i flere udgaver (`samme_som`), tager overskriften fødsel, død og floruit
  samlet fra den første post, der siger noget om datoerne: den kanoniske (nyeste) først, derefter aliaserne. Felterne
  flettes ikke enkeltvis (før: Siwert fik fødsel fra én 1939-dublet og død fra en anden). Tallene (`born`/`died`, spænd)
  følger samme post, så sortering, søgning og jubilæumskort ikke bruger et ældre gæt. Siger den nyeste udgave intet om
  datoerne, bruges den ældres udsagn samlet. Ældre udgavers datoer står fortsat på personsiden (»Kun i DAA 1939«).
- **Forbehold bevares.** En sammenfoldet persons år vises kort (`kortLivsdato`): »efter 1575«, »o. 1500«,
  »147(5?)«, »1342/1353«, »1678?«; dag og måned falder bort som før. »147(5?)« regnes som 1475 (person 77 blev regnet
  som død år 147).
- **Erstatter** to tidligere regler i sammenfoldningen: floruit som forening over alle poster (visning-floruit; 5 par
  får nu kun den nyeste udgaves spænd, fx Ghese 1475–1496 i stedet for 1456–1503) og 21/11-reglen om, at et alias'
  årstal eller dødstekst flettes ind ved siden af den kanoniske posts dato.
- **Forudsætning:** den kanoniske post er den nyeste udgave. Målt i prod 24/11 over 815 afklarede `samme_som`-par: intet
  par peger mod en ældre udgave; 47 par har ingen målbar udgave. Omfang: 4 fødsler og 15 dødsår kom før fra en ældre
  udgave; 11 personer får fortsat hele udsagnet fra 1939, fordi 2018-20 intet siger om datoerne.
- **Ingen undtagelse for »† ung«/»† lille«** (projektejeren 24/11: »lad os holde reglen«). Har den nyeste udgave en
  fødsel, men ingen død i visningscachen, vises et ældre »ung«/»lille« ikke. Rammer 3 personer: 100 og 333 (kun 1939
  skriver det) og 102 (2018-20 skriver »ung«, men som tekst uden dato, som #396 holder ude af `visning_doed`).
- **Kendte rester:** jubilæumskortene (`packages/feed/src/pool.ts`) regner stadig »efter 1575« og »ca. 1484« som
  eksakte år. Personerne 23 og 122 har en floruit i 2018-20, der strider mod 1939's livsdatoer (sandsynligvis forkert
  kobling eller floruit) og viser nu »Nævnes …«.
- **Teknik:** `packages/core` (`collapseSameAs.ts`, `fields.ts`), så web og mobil får det samme. Ingen DB-ændring.

## BESLUTTET: portrætterne fra DAA 2018-20 importeres som redaktionelle medier, synlige uden afklaret ophavsret (2026-11-24)

> Projektejeren 24/11 (spor 2 i POC-klargøringen): »Vi laver foreløbig kun POC, så jeg vil gerne have alt med. Når
> foreningen har taget stilling, så må vi afklare det juridske, og fjerne ting vi ikke kan vise.« Spec:
> `docs/superpowers/specs/2026-11-24-billeder-2018-20-design.md`.

- **Rettigheder:** alle importerede billeder får `maa_publiceres = true` og `rettigheder_status = 'ukendt'` (ærligt:
  ikke afklaret). Flere er nyere værker med ophavsret (fx »Malet 1983 af Gertrud Boberg«). Før bredere visning skal
  foreningen tage stilling; billeder, der ikke må vises, skjules (`red_set_media_rettigheder`) eller fjernes. Alle kan
  findes igen på `original_filnavn LIKE 'daa-2018-20-s%'` og kreditlinjen »Gengivet fra Danmarks Adels Aarbog 2018-20,
  s. N«.
- **GDPR:** billeder af levende kobles som alle andre; `media_afbilder_skjult` skjuler dem for gæster. Et billede, hvor
  blot én afbildet person ikke kunne kobles sikkert, importeres skjult (`maa_publiceres = false`).
- **Redaktionel upload, ikke genimport:** importen går gennem de samme `red_*`-RPC'er som redaktørfladen
  (`R/billeder-2018-20-load.R`), ikke gennem evidenskæden. Kreditlinjen er fritekst (kildebinding af medie-fakta er
  hullet i #389).
- **Portrætvalg:** bogens billede kobles altid til personen. Har personen billeder uden valgt portræt, låses det viste
  før koblingen, så læseren ser samme portræt som før; har personen ingen, bliver bogens billede portrættet af sig selv.
- **Forsiden** tæller nu billeder som indhold (krav 8 i minimumskravene): web og Edge-filen (format v2) sender
  `personerMedBillede`; kun gæste-synlige billeder tæller. Mobilens forside følger i #457.
- **Runde 2 (samme dag):** 6 segl og 5 medaljer importeret med kuraterede koblinger (`slags` = `segl`/`medalje`); billeder
  af personer, der ikke findes (sidelinjerne VI og VIII), ligger skjult og ukoblet.
- **Runde 3 (samme dag):** 20 våben, valg »B«: ingen nye våben-enheder. Slægts- og rangvåben kobles til slægten/linjerne
  (og Vallø til godset og Anna Sophia), personvåben til personerne; våbensiden får et galleri med alle bogens våben. De to
  eksisterende `coat_of_arms` får ikke bogens billede (web vælger hovedbilledet uden fast orden). Revenfeld-våbnet er
  udeladt efter projektejerens ønske.
- **Udskudt:** gravplade, miniature og godsbilleder uden for portrætafsnittet og en fast ordliste for `media.slags`
  (i dag fritekst).

## BESLUTTET: minimumskrav til personer på forsiden (2026-11-24)

> Projektejeren 24/11 (»ja til dem alle«, efter forsiden viste »(Søn) Reventlow« to gange). Spec:
> `docs/superpowers/specs/2026-11-24-forside-minimumskrav-design.md`. Gælder kun forsiden; personsiden viser stadig alle
> offentlige personer.

- **Hvem:** sikkert død (som før), rigtigt navn (ikke »(Søn)«/»N. N.«), blev mindst 15 år (og ikke »† ung«/»lille«),
  død for mindst 25 år siden (uden dødsår: født for mindst 145 år siden) og har noget at fortælle: biografi på mindst
  200 tegn, titel, embede, en hændelse uden rygrad eller et billede. Ukendt alder udelukker ikke.
- **Højst ét kort pr. person.** Den tilfældige prioritet afgør hvilket; fastgjorte og låste kort vinder.
- **»Nævnt i Aarbogen« slået fra** (`TEMP_DISABLED_KINDS`): typen handler om personer uden indhold. Koden og testene
  bliver, så den kan tændes igen.
- **Billeder tæller først med spor 2:** motoren tager `personerMedBillede`, web sender det ikke endnu (9 personer i dag).
  **Embeder tæller kun på mobil** indtil web's feed indlæser dem (`feedAux.ts`: `officesBy: {}`); titlen dækker de fleste.
- **Teknik:** et valgfrit flag `FeedInputs.forsideKrav` i `packages/feed` (`forside.ts`), sat af web og mobil. Uden
  flaget er ordningen uændret, så ekvivalenstesten mod den frosne `orderReference.ts` stadig beviser trækningsløkken.
  *Følge:* web's genopbygning (`resumeStream`) springer også allerede viste personer over.

## NOTERET: robotter kan gå direkte til Supabase — to huller i anon-fladen og tre åbne valg, åben backlog (2026-11-24)

> Baggrund: robottrafikken på reventlow.dk (TNG) okt.–nov. 2026 — op til 44 000 kald/døgn, SQL-injektionsscannere,
> proxy-flåder fra tusindvis af privatforbindelser og AI-crawlere i uendelige URL-rum. Web og mobil kalder Supabase
> direkte med den offentlige anon-nøgle, så en robot kan springe appen over; Vercel/Cloudflare foran sitet beskytter
> ikke `…supabase.co/rest/v1` og `/rpc`. Kodereglerne står i `CLAUDE.md` (»Robotter og misbrug«).
> - **Hul 1 (backlog):** `public_person_facts(bigint[])`, `public_person_bio_source_versions(bigint[])` og
>   `public_family_sources(bigint[])` er kaldbare som anon uden loft på array-længden — én anon-forespørgsel kan bede
>   om alle offentlige personer. Mønster for rettelsen: `public_haendelse_feed` (afviser for store grænser med `22023`).
> - **Hul 2 (backlog):** ingen `ALTER ROLE … SET statement_timeout` i `schema.sql`/`db-migrations.sql`; prod hviler på
>   Supabases standardværdier (`authenticated` målt til 8 s 18/11, `anon` ikke målt). Mål `anon` og overvej at pinne
>   begge i skemaet.
> - **Åbne valg for projektejeren:** (1) skal læsning kræve login (forretningsmodellen — medlemmer gratis, forskere
>   abonnement — peger måske allerede derhen; det fjerner det meste af anon-fladen); (2) når review 37 C10 åbner for
>   søgemaskiner: offentlige sider forhåndsgenereres statisk, så crawlere rammer CDN'en og ikke RPC'erne; (3) udgiftsloft
>   og alarm hos Vercel og Supabase før lancering, så en robotbølge ikke bliver en regning.
> - **Opfølgning samme dag:** en samlet gennemgang (kun læsning) af anon-, authenticated-, storage-, auth- og
>   klientfladen står i **#462** (label `parkeret`, tages op hvis projektet går videre end POC). Hul 1 og 2 og de tre
>   valg er tjekpunkter dér. Målt i prod: `anon` har statement_timeout 3 s. Projektejeren slog Supabase-tilmelding fra
>   24/11 (`disable_signup: true`, verificeret); ingen klient havde en tilmeldingsflade.

## BESLUTTET: forsidens data pakkes færdigt af en Vercel-funktion bag Vercels CDN (2026-11-24)

Forsiden hentede biografier, hændelser, livsdatoer, historier og nævnt-grundlag direkte fra Supabase ved hvert besøg
(100+ kald, 10-12 s; en del ramte gæsternes 3 s-loft), så de første seks kort blev datokort. Nu samler
`web/api/forside-data.ts` de rå svar i én fil, som Vercels CDN gemmer; browseren blander stadig kortene tilfældigt pr.
besøg. Spec: `docs/superpowers/specs/2026-11-24-forside-data-cache-design.md`.

- **Kun anon-nøglen.** Funktionen henter som gæst; RLS og de offentlige RPC'er afgør, hvad der kommer med. Aldrig
  service-rollen. *Følge:* hver offentlig tabel, forsiden læser, skal være RLS-sikret som i dag — filen er offentlig og
  ens for alle.
- **Edge-runtime** (`export const config = { runtime: 'edge', regions: ['fra1'] }`): Vercels Node-runtime samler ikke
  koden, og ESM-importen af workspace-pakker, der kun findes som TypeScript-kilde, fejlede ved kørsel (500 på previewet
  24/11). Edge samles af Vercel til én fil; genereringen tog ~13 s lokalt mod prod (Edge-loft: svar inden 25 s).
- **Cache:** alt komplet → `s-maxage=3600, stale-while-revalidate=86400` (projektejeren 24/11: hellere en langsommere
  opdatering end en langsom forside; en person gjort privat kan stå i den offentlige fil op til ~25 t, men vises ikke på
  siden, fordi gæstens model ikke har personen); noget mangler eller er delvist → `s-maxage=300` (browseren pakker fail-closed ud, og en fejl giver ikke en ny
  generering ved hvert besøg); personlisten kan ikke hentes → `503` + `no-store`. Klienten afviser en fil ældre end
  48 timer.
- **Alle får filen**, også indloggede (projektejeren, valg A): en rettelse ses straks på personsiden og inden for en time
  på forsiden.
- **Fravær:** en ufuldstændig fil, eller en fil der ikke dækker browserens model (en ikke-levende person tilføjet efter
  generering), giver ingen »Nævnt i Aarbogen«-kort.
- **Tilbagefald:** mangler filen (kold cache efter deploy, fejl, for gammel, over 2 s), henter forsiden direkte som før.
- **Rutine før fremvisning:** varm filen med `curl -sI https://<side>/api/forside-data` (uden tidsgrænse; browseren
  giver op efter 2 s) og se `x-vercel-cache: HIT` ved andet kald — samme rutine som at holde basen vågen.

## BESLUTTET: klienterne kan kun kalde en fast liste af public-funktioner; S7 og S10 lukket (#397 ceremoni 1, 2026-11-24)

> Projektejeren 24/11 (valgte efter forklaring: »mål og sæt 4×«, S7 »luk som accepteret«, S10 »luk«):
> - **S9:** målt i prod var 29 public-funktioner uden for `red_*` kaldbare af gæster. De 9, der kun er triggere eller
>   interne skrivere (`log_change`, `trg_*`, `regen_person_visning`, `_regen_mentions_for`, `parse_mentions`), mister
>   EXECUTE for PUBLIC/anon/authenticated (DO-blokken `$review37_c1_execute$` i `db-rls.sql`). Resten — gæste-API'er,
>   RLS-hjælpere, beregnede felter og for authenticated `current_rolle`/`hist_*` — står i verify-enheden `c1` som en
>   præcis liste. **Konsekvens for nyt arbejde:** en ny public-funktion uden for `red_*`, som en klient skal kunne kalde,
>   skal føjes til `c1`-listen (og ved anon til denne fil, jf. reglen om anon-grants); alle andre skal REVOKE'es fra
>   PUBLIC, anon og authenticated ved navn (Supabase giver EXECUTE direkte, ikke kun via PUBLIC).
> - **Nye funktioner lukket som standard** (projektejeren 24/11, funktionsdelen af R37S8-2-2): `postgres`' standardrettighed
>   i public gav anon og authenticated EXECUTE på hver ny funktion (målt i prod; et frisk byg har den ikke). Samme DO-blok
>   fjerner den; `service_role` beholder sin. En ny funktion skal derfor have en eksplicit GRANT for at kunne kaldes af
>   klienterne — som `red_*` og `public_*` allerede får. `supabase_admin`s egne standarder kan vi ikke ændre, men
>   migrationerne opretter funktionerne som `postgres`.
> - **S6:** `red_suggest` afviser værdi over 40.000 bytes, kildefelt/note over 4.000, art/felt over 64 og payload over
>   64 kB (`FORSLAG_FOR_STORT`), og en subjekttype, der hverken er en public-tabel eller et klientkaldenavn (`slaegt`,
>   `arms`, `org`, `feed`, `storage`; `FORSLAG_UKENDT_SUBJEKTTYPE`). Lofterne er 4× de største værdier i prod 24/11
>   (længste narrativ 9.193 bytes, længste note 373; 0 forslag).
> - **S7 lukket som accepteret latent:** 348 af 352 SECURITY DEFINER-funktioner har ikke `pg_temp` sidst i
>   `search_path`. pg_temp søges aldrig for funktioner, og REST-klienter kan ikke oprette temp-objekter; en rettelse
>   ville røre 348 funktionshoveder. Nye og ændrede funktioner får `pg_temp` sidst, når de alligevel røres.
> - **S10 lukket som ikke et fund i prod:** `red_apply_reimport_cases`/`red_reverse_reimport_cases` er slået fra under
>   kontrakt v2 og kun kaldbare, hvis `red_authorize_reimport` mangler; låserækkefølgen er en kontrakt, `db-verify.sql`
>   håndhæver. Genimport-koden røres ikke.

## BESLUTTET: klienter har kun læseret i public; skriveret er en eksplicit undtagelse (#397 R37S8-2, 2026-11-23)

> Projektejeren 23/11 (valgte »alle tabeller« + tællere + fremtidige tabeller, efter forklaring): gæster (`anon`) og
> indloggede (`authenticated`) har kun SELECT på public-tabeller og -views og ingen ret på public-sekvenserne.
> Supabases standardrettigheder havde givet dem INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER/MAINTAIN på ~30
> tabeller og alle 4 views i prod; RLS var eneste mur, og TRUNCATE/MAINTAIN dækkes slet ikke af RLS. Ikke et åbent hul
> (PostgREST har intet TRUNCATE, ingen skrivepolitik uden for bookmark, views er security_invoker), men nu er der to mure.
> Også `postgres`' standardrettigheder i public er strammet, så **en ny public-tabel får kun SELECT** for de to roller
> og en ny sekvens ingen ret. Konsekvens for nyt arbejde: skal en klient skrive direkte i en tabel (i dag kun
> `bookmark`: INSERT + DELETE), kræver det en eksplicit GRANT **inde i** blokken `$review37_r37s8_2_skriveret$` sidst i
> `db-rls.sql` (blokken fjerner enhver ikke-SELECT-ret givet tidligere i filen) **og** en linje i verify-enheden
> `r37s8-2`'s tilladte mængde. Alle andre skrivninger går gennem SECURITY DEFINER-RPC'er. Standard-SELECT er bevidst bevaret (alle
> læsetabeller bygger på SELECT + RLS); **en ny public-tabel skal derfor have RLS slået til**, ellers kan alle med den
> offentlige nøgle læse den. Verify-enheden `r37s8-2` kræver RLS på hver public-tabel (alle 43 har det i prod), så en
> glemt tabel fanges allerede i CI.

## BESLUTTET: trin 6 er afsluttet; beslutningspunktet efter trin 6 er åbent og uafgjort (2026-11-22)

> Projektejerens valg 2026-11-22: luk trin 6 formelt, men først efter en måling af de tunge personsider (spec'ens
> sidste ubeviste punkt), og registrér beslutningspunktet uden udfald. Pkt. 4: projektejerens ja 2026-11-23 til
> forslaget om de tre ubrugte mekanismer.

**Baggrund:** Posten 2026-10-28 lader projektets mål slutte med trin 6 og kræver et beslutningspunkt bagefter. 6a-6e
var i prod 2026-11-14, men roadmap og status stod stadig på trin 6 som aktivt mål, og spec'ens §8 (b) »personsiden for
de tungeste personer svarer under anons grænse med god margen« var ikke målt.

**Besluttet:**
1. **Trin 6's færdigbevis (a)-(c) er nået** ([færdigbevis](evidensbaseret-genimport/trin6-faerdigbevis.md)). Målt
   2026-11-22 som `anon` mod prod: de tungeste sider pr. samlet side (`samme_som`-komponent), 57 sideindlæsninger og 0
   fejlede kald; serverens tid for koordinatkaldet 336 ms og for den tungeste komponents fakta 484 ms mod grænsen 3 s
   **pr. kald**. Hele siden viser »Fakta« efter 3,6-4,7 s, også en let side, fordi den sender 31-46 kald samtidig: et
   brugeroplevelsesspørgsmål, ikke anons grænse (kendt rest). En rettet værdi (1071: »Dellev« → »Detlev«,
   `bogen_har_ret`) er vist og bundet til bogens post; en 1939-person uden modpart (1235) viser 4 bundne 1939-fakta.
2. **Beslutningspunktet er åbent.** Roadmap og status har intet aktivt programmål, før projektejeren vælger stop,
   fortsæt med 7a eller forelæg foreningen en fortsættelse; valget registreres som en ny post her. Indtil da gælder
   posten 2026-10-28 pkt. 4: arbejde, der kun tjener skalering, tages ikke ind.
3. **Kendte rester følger med og skjules ikke** (færdigbevisets sidste afsnit): personsidens samlede tid (~4 s),
   biografilæserens fart (udskudt »til før projektets afslutning«, #422), stående forslag (1939: 25 forslag og 203/5/4 relationer; 2018-20: 59
   `SKRIVEMAADE`), 6d-2b's kendte begrænsninger, #409, #388 og 1939's 16 `[NY]`-records (#160).
4. **Tre deployede, ubrugte mekanismer er ikke mangler** og beskrives sådan i status (2026-11-23):
   kildetekst-revisionen er bevidst ikke anvendt på en 1939-helpost (samme mekanisme som kilde 1, i prod 2026-11-08);
   #244's rettelsesvej er en reserve, fordi fejlen aldrig opstod i prod; C3's reversal er ikke udført, og om den stadig
   kan køres uden at bryde senere 1939-data, er ikke vurderet, så den regnes ikke for en tilgængelig fortrydelse. Skal C3
   en dag fortrydes, vurderes det først.

## BESLUTTET: et redaktionelt valg af konklusion gør den gyldig; et tilbagetrukket slot har ingen gældende konklusion (#397 D4+D10, 2026-11-22)

> Projektejeren 22/11 (valgt blandt to: »altid gyldig« frem for »kun tilbagetrukket«): **»Gør til konklusion«
> (`red_set_konklusion`) sætter status `afklaret`, uanset om konklusionen var tilbagetrukket eller omstridt.** Samme regel
> som de øvrige valg-funktioner (`red_upsert_fakta`, `red_vaelg_foraeldre`): et eksplicit redaktørvalg er en afgørelse.
> Før skiftede kaldet kun den valgte påstand, så en tilbagetrukket konklusion forblev skjult, mens kaldet meldte succes.
> Følge: et valg på en omstridt konklusion fjerner »omstridt«; det vil redaktøren. I prod findes én omstridt konklusion
> (på en relation), som appen ikke kan nå ad denne vej, og 0 tilbagetrukne fakta-konklusioner, så intet skifter i dag.
> - **Redigering og sletning er ikke valg:** `red_edit_oplysning` og `red_slet_oplysning` peger konklusionen om, men
>   lader status stå. En tilbagetrukket markering forbliver tilbagetrukket, når dens påstand rettes.
> - **D10 følger af samme opfattelse:** et tilbagetrukket forældrefamilie-slot (fx efter `red_slet_familie_link` af
>   barnet) har ingen gældende konklusion. `red_tilfoej_foraeldre_paastand` behandler det som et slot uden konklusion:
>   matcher den nye påstand barnets projektion, bliver den den afklarede konklusion; ellers står den som kandidat. Før
>   blev den en falsk konflikt med den fjernede familie (slottet `omstridt`, barnets projektionsrække konfidens
>   `omstridt`).
> - **Kendt rest:** redaktionens kernefelter (`joinEvidence` i web) viser den valgte påstand som konklusion uanset
>   status, så knappen »Gør til konklusion« mangler på netop den påstand i en tilbagetrukket konklusion. I dag kan
>   kernefelterne ikke tilbagetrækkes fra appen, så det er latent.

## BESLUTTET: én sletteknap — systemet vælger, og den simple sletning afviser en ikke-offentlig person (#397 P11, 2026-11-22)

> Projektejeren 22/11: **én knap, systemet vælger** — og det skal være tydeligt for redaktøren, om historikken beholdes
> eller alt slettes, og hvordan man får det ene eller det andet. Web: én »Slet person…«; dialogen viser »Slet person —
> kan fortrydes« (historikken gemmes; sekundært valg »Slet helt i stedet (GDPR, kan ikke fortrydes)…«) eller går
> direkte til »Slet helt — kan ikke fortrydes« med årsag og vej til en fortrydelig sletning. Mobil (dev-only) har kun
> den fortrydelige vej og henviser ellers til web.
> - **Afvisning i stedet for låsning:** `red_slet_person` afviser en person, der ikke er offentlig
>   (`public.person_offentlig`: levende/ukendt, privat, staged eller skjult af sin samme_som-gruppe), med
>   `SLET_KRAEVER_SLET_HELT: <årsag>`. Vi låser/skjuler ikke familier, billeder og aliaser ved den simple sletning,
>   fordi en ikke-offentlig persons oplysninger alligevel skal GDPR-slettes: change_event-historikken, som gør
>   sletningen fortrydelig, bevarer dem ellers. En offentlig person indgår ikke i nogen skjul-regel (`family_offentlig`,
>   `media_afbilder_skjult`/`_privat`, `person_gruppe_skjult`), så dens fortrydelige sletning kan ikke gøre noget mere
>   offentligt. Tjekket står efter rollegaten (intet orakel) og efter personlåsen. Regel ét sted:
>   `private.person_slet_aarsag`; `red_slet_person_preview` giver `kan_fortrydes` + `aarsag`. Klienterne er fail-closed:
>   et preview uden feltet giver aldrig den fortrydelige vej.
> - **Følger, projektejeren skal kende:** en person oprettet i redaktionen er privat (`red_opret_person`), så den skal
>   enten have »Privat« slået fra eller slettes helt. En ikke-offentlig person, som »Slet helt« blokerer (fx
>   `samme_som_knudepunkt`, `link_i_tekst`, åben batch), kan nu ikke slettes ad nogen vej, før blokeringen er fjernet;
>   før kunne den simple sletning bruges. `levende` kan ikke rettes i redaktionen i dag.

## BESLUTTET: en familie uden medlemmer er ikke offentlig (#397 S3, 2026-11-22)

> Projektejeren 22/11 (»ja«, efter forklaring): `family_offentlig` kræver nu mindst ét medlem. Før var en familie
> uden medlemmer offentlig, så fakta og billeder, der står tilbage, når en redaktør fjerner partnernes koblinger (fx en
> vielsesdato for en nulevende), ville blive synlige for gæster. Målt i prod: 0 af 676 familier uden medlemmer, så intet
> skifter i dag; læserne ser familier gennem deres medlemmer og mister intet. Følger: et ikke-eksisterende familie-id er
> også falsk; et medlem kan ikke sende forslag om en tom familie (`FORSLAG_SUBJEKT_UTILGAENGELIGT`, samme fejl som for
> skjulte og ikke-eksisterende, så intet orakel); billed-gaten skjuler et billede af en tom familie. Den inlinede kopi i
> `regen_person_floruit` er uændret: den læser kun familier, hvor personen selv er partner. Medlemmer bruger samme
> billedpolitik som gæster (`media_synlig_anon`), så billedet er også skjult for dem; redaktionen ser alt.

## BESLUTTET: review 37's databasefund (pakke B) — syv afgørelser (#397, 2026-11-22)

> Målt i prod (læse-kun) og afgjort af projektejeren 22/11; tal og måleforespørgsler i #397 (kommentar 22/11).
> - **D1:** slægtsnavnet i visningen hentes fra både linjekoden og linjemedlemskabet (504 personer får efternavn,
>   0 i karantæne). Blok 2.
> - **D3:** ved flere afklarede navne/datoer vises den første i bogens orden (som titel siden #396); 0 visninger skifter.
>   »Ret« rammer fremover den viste oplysning. Blok 2.
> - **S2:** redaktionen må bogmærke skjulte personer; medlemmer afvises med samme fejl, uanset om id'et findes. Blok 1.
> - **D7:** en udgaves publicering logges som ændringssæt og kan fortrydes med ét klik. Blok 1.
> - **S4:** et billede må afbilde person, gods, våben, linje, familie og sted. Billed-gaten skal derfor også følge en
>   families synlighed. Blok 3.
> - **D5 (F):** 0 omvendte datointervaller i prod, så reglen gælder alle rækker. Blok 2 (RPC) og 3 (CHECK).
> - **D5c (G):** afvisning af ukendte faktatyper/roller udskydes til #433 (kræver oprydning af vocab-seeds).

> **Blok 3's ikke-oplagte valg (gren `fix/397-db-blok3`, 2026-11-22):**
> - **Relationens dato-regel:** start-parret og slut-parret hver for sig i orden, og `start_min ≤ end_max` (tidligst mulige
>   start efter senest mulige slut er en modsigelse). `start_min > end_min` afvises ikke: det er blot løse grænser.
> - **Lukkede lister udledt af writerne, ikke kun af prod:** `family_member.rolle` tillader også `red_tilfoej_barn`'s
>   `adopteret_barn`, `plejebarn`, `stedbarn`; `conclusion.status` tillader også `tilbagetrukket` (`red_tilbagetraek_fakta`,
>   `red_slet_familie_link`) og `forældet` (datamodel-oversigt.md). Kvalifikatoren følger assertion-kolonnens ni værdier.
>   Redigerings-RPC'erne med fri kvalifikator (fakta, story, OCR-felt) afviser med `DATO_KVALIFIKATOR_UGYLDIG`.
> - **`afbildet` mod et faktum** (testfixturens vielsesfoto) er ikke på projektejerens liste og afvises nu; ingen klient
>   tilbyder det.
> - **Personsletning:** et billede af en familie, der slettes med personen (Fam_del) og lever videre på en anden kobling,
>   låses (NY-E), hvis familien var skjult før sletningen — uanset den slettede persons egen synlighed.

## BESLUTTET: en model må læse `work/` (2018-20) og `work_2018_saerudgave/`; præsenslisterne forbliver spærret (#397 C6, 2026-11-22)

> Projektejeren 2026-11-22: »Claude må læse work for det er publiceret data allerede«. Samme begrundelse som for
> `work_1939_stamtavle/` (21/11): udtræk af en trykt, publiceret udgave. **Gælder kun læsning af en model;** mapperne
> committes stadig aldrig, og synlighed i appen (`person.levende`, RLS) er uberørt. `work_presens*/` (nulevende) og
> `tmp/`, dumps og `.env` afvises i `.claude/settings.json` (`permissions.deny`). Samme dag: »work_2018_saerudgave er også
> publiceret« — den må også læses. CLAUDE.md er rettet tilsvarende.

## BESLUTTET: hændelseslaget opløser s.å./s.m./s.d. fra konteksten; udaterede parkeres (#130, 2026-11-21)

- **Valg (projektejeren 21/11):** i #130's udtræk havde 312 af 3.966 hændelser ingen dato, mest
  »s.å. (29. maj)«. Projektejeren: »s.m. betyder samme måned, s.d. betyder samme dag — kan de ikke
  bruges? og dem som ikke kan løses, kan vi lægge dem til side til senere gennemgang«.
- **Regel (H9 i `validate_haendelser.py`):** kun når den fælles parser ikke giver nogen grænse.
  Datoen tages fra den nærmeste foregående dato i samme narrativ; et nyt årstal nulstiller
  måned/dag, så `s.m.`/`s.d.` ikke gættes på tværs af år. `date_raw` forbliver ordret; hver
  opløsning logges som H9-advisory. 259 opløst; stikprøver mod teksten korrekte.
- **Afgrænset til hændelseslaget.** `derive_date_info` i daa-extract opløser stadig bevidst ikke
  ankre (docstring »BEVIDST UDELADT«): der er fakta evidens, og en falsk opløsning bryder den.
  Hændelser er regenererbar formidling med ordret klausul, så en sjælden fejl giver et kort på
  forkert plads i tidslinjen, ikke en forkert påstand.
- **Parkering (`parker_udaterede.py`, trin ③c):** hændelser uden nogen grænse (34, fx
  »1842‑1846 og 1855‑«, »4 Dec.«) loades ikke, men gemmes til gennemgang. **ÅBEN:** gennemgå eller
  drop dem; hvis parseren lærer sammensatte datoer, kommer de med ved næste load.

## BESLUTTET: hændelser ændrer ikke en biografis synlighed; feedet henter hændelser i bidder (2026-11-21)

> Projektejeren 21/11 (review 37 A2 + Y3, #397). Spec: `docs/superpowers/specs/2026-11-21-review37-a2-y3-haendelser-design.md`.
> Målt i prod samme dag: 0 hændelser; alle 4.697 attesterede tilstande og 550 legacy-grundlinjer har `has_haendelse=false`.

- **A2:** `has_haendelse` i `narrative_publication_state` låses til `false` (udfaset). Hændelseslåsen (ingen tekstrevision,
  når der er hændelser) læser tabellen direkte. Fravalgt: at sammenligne tilstande uden feltet (ændrer gaten); at fjerne
  feltet (skjuler alle publicerede tekster).
- **Y3:** ny RPC `public_haendelse_feed` i bidder, gaten én gang pr. narrativ, filtre på hver række, krypteret
  bladremærke (pgp_sym med privat nøgle). Fravalgt: server-side udvælgelse af forsidens kort; gemt synlighedsbeslutning
  (cache).
- **Y3, alle roller får gæsternes regel i feedet** (projektejeren 21/11, under Task 2): også redaktøren. Feedet er en
  læserflade; redaktøren ser fortsat alt i redaktionsfladerne og via tabellens `redaktion_read`. Bevidst undtagelse fra
  mønstret »redaktøren ser levende« (2026-11-13), som gælder personsidens læse-RPC'er. Fravalgt: en redaktørgren som
  i `public_person_facts` (bevarer redaktørens nuværende feed, men gør feedet rolleafhængigt).
- **#130** må først køres, når A2, RPC'en og den udrullede webklient er i prod og efterkontrolleret som anon.
- **Fortrydelse under hændelser** (projektejeren 21/11, efter Codex kode-runde 1 og 2): uden hash-drift læser
  fortrydelsen låsen direkte. Med hændelser på narrativet afvises en fortrydelse, der ændrer teksten, eller som gør en
  ikke-kladde til kladde igen (fortrydelse af `published`). Fortrydelse af `withdrawn`, `draft_created` og legacy-hændelser
  og kladde→kladde uden tekstændring er tilladt. Fravalgt: at afvise alle fortrydelser (spærrer genpublicering efter
  tilbagetrækning); at tillade kladde→kladde med tekstændring (projektejeren: behold afvisningen som før A2).
- Genimport-fortrydelse påvirkes ikke af hændelser (kvitteringen er kladdens tilstand), **undtagen** når den ville ændre
  en kladdes tekst under hændelser; den afvises som før A2.
- Kendt begrænsning: bladringen opdager ikke, at hændelsesprojektionen udskiftes midt i en sidevisning (spec §4.2).
- **Udrulning uden politikgenskabelse** (projektejeren 21/11, Task 5): prod får blokkene `review37-a2`/`review37-y3` +
  ACL-blokken fra `db-rls.sql`, ikke hele `db-rls.sql`, hvis 95 `DROP/CREATE POLICY` ville låse tabellerne for gæsternes
  læsninger under hele transaktionen. Opgraderingstesten beviser, at hele filen oveni intet ændrer.

## BESLUTTET: synlighed pr. samme_som-gruppe — levende og privat smitter, staged gør ikke (#415, 2026-11-21)

**Regel.** En person-række er kun offentlig, hvis den selv er det (afdød, ikke privat, ikke staged) **og** intet andet
medlem af dens samme_som-gruppe er levende (også NULL = ukendt), privat eller mangler som række
(`person_gruppe_skjult`, kaldt af `person_offentlig`). Gruppen er alle samme_som-kanter i begge retninger, ikke kun
afklarede: læserfladen folder alle kanter sammen, og en uafklaret identitetspåstand skal fail-close. Kaskaden til
fakta, relationer, narrativer, familier, koordinater og biografi-RPC'erne følger af, at de alle går gennem
`person_offentlig`/`entitet_offentlig`; `visning_floruit`'s inlinede familieregel kender også gruppen, og cachen
regenereres for hele gruppen, når en persons flag eller en samme_som-kant ændres.

**Afvigelse fra noten nedenfor (»alle rækker i gruppen offentlige«).** `staged` smitter ikke. Det er rækkens egen
kurateringstilstand (en ny-udgave-post, som redaktøren ikke har afstemt), ikke et udsagn om mennesket. Målt i prod
2026-11-21: den bogstavelige regel ville have skjult 7 døde, offentlige personer (13, 43, 134, 178, 298, 1048, 1354),
hvis eneste skjulte gruppemedlem var en staged 1939-række. Med reglen her skifter ingen personer synlighed i prod.

**Ydelse.** Hjælperen er plpgsql (planen genbruges; en sql-funktion kaldt inde fra en anden planlægges forfra ved
hvert kald) med LATERAL-opslag i hver retning og to delindekser på samme_som-endepunkter. Stand-in med prod-data:
gæstens fulde faktaliste 0,22 → 0,38 s, relationer 0,10 → 0,17 s, koordinater 0,11 → 0,15 s (anon-loftet er 3 s).

**Følge.** Pligten »kør omfangsmålingen efter hver ny sammenfoldning« bortfalder; db-verify's blok #415 måler
lækagen ved hver verify. 21/11-datarettelsen (1434/1343/1344 `levende = true`) bevares; reglen ville dække dem uden.

## NOTERET: sammenfoldede rækker arver ikke den kanoniske persons skjulthed — lukket i data, reglen åben (2026-11-21)

**Fund.** `person_offentlig(pid)` (db-rls.sql) afgør synlighed ud fra rækkens egne `levende`/`privat`/`staged`. En
afklaret `samme_som`-alias fra en ældre udgave kan derfor være offentlig, selv om dens kanoniske person er skjult.
Målt i prod 2026-11-21 (læse-kun): præcis tre sådanne par, alle 1939-aliaser af nulevende (1434→381, 1343→453,
1344→454). Fire omvendte par (offentlig kanonisk, skjult alias: 935→13, 933→43, 1014→1048, 967→1354) lækker ikke,
fordi aliasets data ikke læses af gæster.

**Gjort.** De tre aliaser er sat `levende = true` (changelog 2026-11-21). Det modbeviser også forudsætningen
»ingen levende i DAA 1939« bag tilladelsen til at give `work_1939_stamtavle/` til en model. Projektejeren genoptog
tilladelsen samme dag med en ny begrundelse: DAA 1939 er en trykt, udgivet bog, så oplysningerne er offentlige.
Tilladelsen gælder kun `work_1939_stamtavle/`, ikke `work/` eller `work_presens/`.

**Åbent → besluttet ovenfor (#415).** Reglen bør være fail-closed for hele sammenfoldningsgruppen, så en fremtidig
sammenfoldning ikke åbner hullet igen.

## NOTERET: review 37's E-blok — LLM-trin spærret, udgavebinding og loader-værn; to åbne afgørelser (2026-11-20)

> Gren `fix/review37-pipeline` (#397: E2-E8). Ren kode og skills; ingen prod-ændring.

- **E2:** `/daa-presens` trin ③ (rekonstruktion pr. gren) er **spærret for sprogmodeller**: `work_presens/` handler om
  nulevende (invariant 8). Noten »GDPR/RLS parkeret i PoC« er ophævet. Validatoren skriver kun antal og regelkoder til
  stderr. **Åbent for projektejeren:** præsenslisten har nu ingen godkendt udtræksvej. En ny præsensliste (2015-17
  o.l.) kræver først en beslutning om, hvem eller hvad der laver rekonstruktionen (fx manuelt).
- **E7:** `model_gennemgang.py` bygger kun modelinput for `import_key` i `MODEL_TILLADTE_UDGAVER` = `{daa:1939}` og
  afviser fail-closed resten. Listen hviler på beslutningen 2026-11-05 (DAA 1939's personer lever ikke).
  **Åbent for projektejeren:** en ny udgave på listen kræver en beslutningspost her først. **PDF-binding (Codex,
  lukket 2026-11-21):** `--pdf` skal have udgavens sha256, før en side læses. For 1939 er det
  `Dansk Adels Aarbog - Reventlow 1939.pdf` (680 sider, `57119755…deba0b7`), den hash alle 1939-rapporternes
  `pdf_sha256` bærer; stamtavle- og udsnit-PDF'erne afvises.
- **E8:** `/daa-extract` trin ③/④b har fået GDPR-forbehold: `work/` sendes aldrig til en model; nye modelkørsler på
  udgaver med levende går kun gennem evidens-runnerens eligibility.
- **E3, E4, E5, E6** (geo-godkendelser, integer64 i hændelses-loaderen, visning-cache og genkørselsværn i
  præsensloaderen) er rene fejlrettelser uden ny politik. E6 sætter bevidst ikke `source.import_key` på
  præsenskilden, fordi nøglen bærer stamtavlernes OCR-journal. Værnet er i stedet et tjek på (slags, udgave) under
  `EXCLUSIVE`-låsen.
- **Roadmap:** forudsætninger før #130/#131/næste præsensliste (posten 2026-11-20 nedenfor); ingen omprioritering.

## BESLUTTET: OCR-rettelse af kildepåstand uden importanker (2026-11-20)

> Projektejeren 20/11. Plan: `docs/superpowers/plans/2026-11-20-ocr-rettelse-af-kildepaastand.md`.

- **Udløser:** 1559 Sophie von Sperling står født »25 Marts 157« (DAA 1939, PDF-side 529; bogen: 1578). Hun har
  intet importanker, så kvalitetsarkets `red_ret_ocr_felt` kan ikke nå hende, og personeditorens `red_edit_oplysning`
  laver en ny påstand, så læsefejlen bliver stående som alternativ. Ca. 1100 personer har ikke anker (2026-07-29).
- **Valg:** ny RPC `red_ret_ocr_paastand` retter en importeret kildepåstand på samme id (B12's OCR-undtagelse). Den
  skriver i den eksisterende journal `paastand_korrektion` med grunden `ocr` (`interpretation_id` NULL) og fortrydes
  med `red_fortryd_change_set`. Webeditoren får »Ret læsefejl« på kildepåstande.
- **Afgrænsning:** kun påstande med `uforanderlig` ikke falsk og præcis én kilde; ikke `forældrefamilie`; ingen gyldig
  binding må brydes; personer, som kvalitetsarket dækker (ét stabilt anker på påstandens kilde, navn/fødsel/død),
  henvises dertil, så samme rettelse ikke får to journaler.
- *Fravalgt:* at udvide `red_ret_paastand` med en fri værdi — ceremoniens garanti »værdien er aldrig fri« gælder
  fortsat der.
- **Roadmap:** et redaktørværktøj uden for genimportkædens aktive mål (som kvalitetsarket); ingen omprioritering.

## BESLUTTET: rettelserne fra review 37 genoptages; P1+P2 løses fail-closed; E1 er ikke et fund (2026-11-20)

> Projektejeren 20/11. *Afløser* »ingen rettelser endnu« i posten 2026-11-19 nedenfor; stopreglerne gælder, til
> det enkelte fund er rettet og i prod.

- **Rettelserne genoptages** i blokke efter #397's rækkefølge, én draft-PR pr. område. Kode uden prod-ændring
  først (A1, redaktionen W, slægtskabsmotoren M); prod-DDL samles i få ceremonier.
- **P1+P2 (løsning A, fail-closed), kun når den slettede var ikke-offentlig** (levende, privat eller staged, dvs.
  `person_offentlig` falsk før sletningen): et bevaret medie, der afbildede personen, bliver automatisk »ikke
  frigivet« (`media.maa_publiceres=false`), så en redaktør bevidst må frigive det igen; og vielsesfakta på en bevaret
  familie, hvor personen var ægtefælle, slettes med personen. *Afløser* for dette tilfælde spec'en for fuld
  personsletning (`2026-11-14-fuld-personsletning-design.md`, »vielsesfakta … bliver stående«); ved sletning af en
  offentlig person gælder spec'en uændret, fordi intet skifter fra skjult til synligt. Fravalgt B: at nægte
  sletningen, til redaktøren selv har ryddet medier og familie. Målt 20/11: 0 af prods 13 medier afbilder en
  ikke-offentlig person, så fejlen er latent.
  **Udvidet samme dag (løsning A):** ikke kun vielser, men *alt* familieindhold på en bevaret familie, hvor den
  ikke-offentlige person var ægtefælle **eller barn** (fakta som skilsmisse, noter, familiebiografier og deres
  evidens), slettes med personen, også rækker der kun findes i historikken (fortrudte). Begrundelse: oplysningerne
  handler om den slettede, og familien kan blive offentlig, når personen forsvinder (fail-closed, invariant 8).
  Billedtitler i bevarede mediers historik følger fortsat spec'en (Q8: til redaktørens kontrol).
  **Afgrænsning, samme aften:** (a) Kun rollerne ægtefælle (`partner`) og `barn` udløser oprydningen; andre
  medlemsroller (fx `plejebarn`) gør ikke. (b) Et billede koblet **direkte** til en bevaret familie
  (familiefotoet) beholder koblingen og låses (`maa_publiceres=false`) i stedet for at blive slettet. Grund:
  redaktionen finder kun billeder via koblinger (der er ingen samlet medieliste), så et låst billede uden kobling
  kunne ikke genfrigives. Noter og forslag på koblingen slettes; dens evidens (påstand, kilde, konklusion) bevares,
  så relationen ikke står uden konklusion (invariant 1), og er skjult, så længe billedet er låst. (c) Et billede,
  hvis eneste kobling var slettet familieindhold (fx et bryllupsbillede koblet til vielsen), slettes helt med fil.
  Fravalgt: at låse sådanne billeder uden kobling (uopfindelige) eller flytte koblingen til familien.
- **M2: »Bekræftet ad N uafhængige linjer«** tæller kun linjer, hvor hvert led er uden konfidens (bogens normale
  tilfælde) eller `sikker`; `sandsynlig`, `formodet` og `omstridt` gør linjen usikker. Målt 20/11: 2.252 af 2.257
  familieled er uden konfidens, 4 `formodet`, 1 `omstridt`.
- **M1: »halv«(søskende) kun ved bevist forskellig anden forælder.** To forskellige forældrerækker er bevist forskellige
  personer, når mindst ét gælder: modstridende kendt køn; levetider der umuligt kan overlappe; eller tydeligt forskellige
  navne (efter små bogstaver, uden accenter og tegnsætning er det ene navns ord ikke alle med i det andet). Overlappende
  levetider beviser intet. Kan det ikke bevises, vises »søskende« uden »halv«. Kendt rest: stavevarianter mellem udgaver
  (»Sophie«/»Sophia«) kan stadig give et forkert »halv«; løsningen er en `samme_som`-kobling i data, ikke i finderen.
  Fravalgt: en mere tilgivende regel (samme efternavn = måske samme person), som ville fjerne »halv« fra ægte
  halvsøskende, hvis to hustruer kom fra samme slægt.
- **E1 lukkes som beslutning:** eligibility-regel 2-4 (evidens-runnerens udelukkelse af tekster, der omtaler
  levende ægtefæller eller børn) binder **ikke** hændelses-passet (`/daa-haendelser`). Hovedpersonen skal fortsat
  være afdød (`export_narratives.R`), og `work/`-mapperne må stadig aldrig sendes til en model.

## BESLUTTET: en ingift kvindes fødenavn er et faktum, ikke en cacheværdi (2026-11-20)

> Projektejeren 20/11 (#401, løsning B). I prod 2026-11-20 (`database-current-state.md` §35).

- **Faktatype `fødenavn`** (vocab; invariant 2): kun slægtsnavnet ved fødslen; en egen titel er et `titel`-faktum.
- **Præsenslistens »født …«** læser afklarede, valgte `fødenavn`-påstande; uden dem `visning_efternavn` (linjens
  slægtsnavn, fx de født-Reventlow-koner). `visning_efternavn` betyder fortsat kun »slægtsnavnet bag navnet«.
- **Ingen dobbelt-visning:** ender navnet på slægtsnavnet i født-klausulen, fjernes det fra navnet i præsenslisten
  (helt ord, uden hensyn til store bogstaver og bindestregs-tegn). Data og personside uændrede.
- **Profilen (afløst 2026-11-30 af #537 øverst: navnet deles i stedet):** fødenavn-linjen vises kun, når den tilføjer noget — ender navnet på fødenavnet (og er der ingen anden
  påstand), skjules den (`byggUdgaveFakta`). Samme sammenligning som præsenslisten (`@daa/core` `slaegtsnavn.ts`).
- **Målform, når flere slægter indlæses:** den trykte præsensliste 2004-06 viser under slægten Ahlefeldt »Beke
  Lensgrevinde Reventlow, født komtesse Ahlefeldt-Laurvig« — præsenslistens hovedrække-form (`formatAnkerNavn`). Den
  form holdes fast for ingifte, også når Beke kommer ind som barn i Ahlefeldt-slægten (`samme_som`; fødenavnet er et
  identitetsbevis). En samlet »Navne og titler gennem livet« på profilen hører til den import.
  **Forudsætning:** formen bygges kun for `person.koen = 'kvinde'` med en ægtefælle, der har en adelstitel som faktum.
  Målt 20/11: ca. 640 ingifte har tomt køn (også Beke, 852). Køn skal sættes (Redaktion `red_set_koen` eller ved
  importen), før formen kan vises for dem.
- *Fravalgt:* at lade 811's håndskrevne cacheværdi stå (forsvinder ved næste redigering) og at rette 811's navn til
  fornavne (personsiden, søgning og træet ville kun vise fornavnet, fordi hun ingen linje har). Udtræk af fødenavn
  for alle ~730 ingifte (løsning C) er ikke bestilt.
- **Lære:** efter en Vercel Instant Rollback promoveres main ikke automatisk; et merget web-ændring kan derfor stå
  uudrullet. Tjek det live bundt efter merge.

## BESLUTTET: visningscachens titel er adelstitlen, livsdatoer kun datotekst (2026-11-20)

> Projektejeren 20/11 (#396). I prod 2026-11-20 (`database-current-state.md` §34).

- **Titel:** har en person flere afklarede titler, viser `visning_titel` adelstitlen (greve, komtesse, lensgreve,
  baron, friherre m.fl.; samme lukkede liste som web's `ADELS_TITLER`, låst af en vitest), ellers den første titel i
  bogens orden (laveste `fact.id`, så `conclusion.id`). Før valgte loaderen den første (`LIMIT 1`) og triggeren den
  alfabetisk sidste (`max()`), så titlen skiftede, når en redaktør rørte personen. *Fravalgt:* alfabetisk regel
  (vilkårlig) og »første titel« uden adelsforrang.
- **Fødsel/død:** `visning_foedt`/`visning_doed` er kun `date_raw`. En udateret dødsoplysning (»ung«, »lille«, »fem dage
  gammel«) ligger i `vaerdi_tekst` og er ingen livsdato; den ville ellers give »2. okt. 1859–lille« og skjule floruit.
  Redaktionen sender altid datoteksten som `p_date_raw`, så redaktørens datoer vises fortsat.
- **Ingifte uden linje (852, 811):** efternavnet i cachen havde ingen kilde. Det blev skrevet direkte i cachen ved en
  manuel SQL-datastrukturering 2026-07-24 til præsenslistens født-klausul (commit `95be4ca4`: »visning_navn/-efternavn
  splittet fra rå-blob'en«), uden om konklusionerne (invariant 4). 852's navn er rettet redaktionelt
  (titlen var skrevet ind i navnet). 811 (levende) er bevidst ikke regenereret, fordi præsenslistens »født …« bruger
  værdien; kildebundet pigenavn er #401.
- **Lære:** floruit-fortrydelsen (`~/.private/visning-floruit/fortryd-definitioner.prod.sql`) gemmer en ældre
  `regen_person_visning` og genindfører `max()`-reglen. Kør den ikke uden at genanvende denne regel bagefter.

## BESLUTTET: `visning_floruit` er en offentlig-sikker cache, kun uden livsdatoer (2026-11-20)

> Projektejeren 19/11 (livsdato-reglen) og bygherre-tjekket i spec'en §5 (*mit valg*-punkterne, godkendt med
> planen). I prod 2026-11-20 (`database-current-state.md` §33).

- **Kun når personen ikke har livsdatoer.** Har personen `visning_foedt` eller `visning_doed`, er floruit NULL.
  »Nævnes« er dokumenteret aktivitet, ikke levetid (invariant 5).
- **GDPR, fail-closed:** vielser tæller kun i familier, hvor `family_offentlig` er sand (ingen levende, ukendte,
  private eller staged medlemmer, også børn). Cachen er én værdi for alle læsere, så den må aldrig vise et år fra en
  familie, anon ikke kan se.
- **Konfidens:** en partner-række med `formodet` eller `omstridt` daterer ikke personen. Usikkerheden vises i
  familieafsnittet, ikke i årstallet (invariant 7).
- **Kvalifikatorer** (`before`, `after`, `about`, sikkerhed) vises ikke og filtrerer ikke; kun årstal. Et omvendt
  interval (`date_min > date_max`) vendes pr. påstand.
- **Kun `regen_person_floruit` skriver kolonnen.** Familie-, medlemskabs- og offentlighedsstierne kalder den og aldrig
  den fulde regen, så de seks andre `visning_*` kun ændres af deres egne kilder (cache-drift: #396).
- **Antagelse:** ingen skriver ændrer `conclusion`, `assertion`, `family_member` eller `person(levende, privat,
  staged)` direkte som `service_role`. Triggerne kalder hjælperne som invoker, og EXECUTE er taget fra
  `service_role`; i dag bruges `service_role` kun til at kalde SECURITY DEFINER-RPC'er.
- **Leverance 2** (årstal i biografierne) bliver nye, kildebundne floruit-påstande gennem evidenskæden
  (`docs/evidensbaseret-genimport/`), ikke skrivning i cachen. §5's beregning tager dem med uden ny kode.
- **Lære:** en PR, der læser en ny kolonne, må ikke merges før prod-DDL'en. Vercel deployer main få minutter efter
  merge. Skriv »MERGE IKKE FØR PROD-DDL« i PR'en.

## BESLUTTET: rettelserne fra review 37 udskydes og samles i ét backlog-issue (2026-11-19)

> Projektejeren, efter helhedsreview 37 (main @ `880ab241`, to bølger, ni Fable-reviewere der kun læste kode).

- **Ingen rettelser endnu.** Alle fund er dokumenteret i
  `docs/reviews/37-helhedsreview-kodebase-2026-11-19.md` og samlet som tjekliste i **issue #397**, ordnet efter
  den foreslåede rækkefølge. Fundene må ikke gå tabt. De lukkes i #397 med PR-nummer, efterhånden som de
  rettes.
- **To stopregler gælder, indtil fundene er rettet:**
  - **P1+P2:** »Slet helt« af en person med billeder kan gøre billedet offentligt for anon. Undgå at slette
    personer med medier.
  - **A1:** kør aldrig hele `db-migrations.sql` mod prod. Kontraktversionen er midlertidigt 1, og
    narrativ-gaten åbner, uden at filen kører i én transaktion.
- **Forudsætninger før #130 (hændelser), #131 (geo) og næste præsensliste:** E1-E8, A2 og Y3 i #397. E1 kræver
  først en afgørelse: binder eligibility-regel 2-4 også hændelses-LLM-passet?
- **Hvorfor:** udviklingen kører videre i parallelle sessioner. Ingen fund er kritiske, og de høje fund (W1, M1,
  M2, E1, E2, P1+P2, A1, Y1) kræver enten egne PR'er med tests eller en afgørelse fra projektejeren.

## BESLUTTET: udgavevælgeren har én chip pr. udgave; enighed mellem udgaver vises ikke; etiketten bærer linjens navn (2026-11-19)

> Projektejeren ud fra Conrad Reventlow (392), der står i to 2018-20-linjer (V-1 og henvisningen III-58).
>
> - **Én chip pr. udgave** med kun udgavens navn (»DAA 2018-20«, »DAA 1939«); afløser spec 6e §5.5 afgørelse 11's
>   chip pr. post og 6e-2's postetiket i chippen. Chippen bærer posten med den fulde biografi: bogpost før
>   overgangsdata, så længste tekst. Henvisningsposter (III-58: »Se V-1.«) kan ikke vælges, men står stadig under
>   »Kilde i Aarbogen«. En kildelinje til en af personens egne poster (også III-58) vælger udgavens chip.
> - **»✓ også i …« vises ikke**; kun »… skriver: …« når den anden bog siger noget andet. »Kun i <udgave>« bliver.
> - **Etiketten bærer linjens fulde navn**: »Reventlow · V. Den grevelige linje af 1673, nr. 1« (`bogensNummer` form
>   'fuld'); feedets kilde-§ beholder den korte form.

## BESLUTTET: personsiden viser kun det, der er — tomme sektioner skjules, kilden står kun nederst (2026-11-19)

> Projektejeren efter gennemgang af personsider (fx 457, 474, 1776).
>
> - **Tomme sektioner skjules** (»Embeder og hverv«, »Besiddelser«, »Billeder og dokumenter«), i stedet for »Ingen …
>   angivet i Aarbogen«. Embeder findes kun som oplysning for 150 af 1.802 personer (målt 19/11); resten står i
>   biografien, så teksten var usand. **1939 har 0 embeder**, fordi trin 6 udskød dem (`embede` er
>   `promotable: false`), ikke af princip: hullet er nu usynligt for læseren og ligger som backlog.
> - **»Gift med« og »Børn« kun med indhold:** »Gift med« kun for gifte; »Børn« for gifte (også »Ingen børn angivet«)
>   eller når der er børn. Et barn, der døde ungt, får ingen af dem.
> - **Kilden står ikke under hvert faktum** (afløser B11 §4.4's kilde pr. faktum): »Kilde i Aarbogen« nederst er
>   nok. Undtagelse: »Andre udsagn« ved omstridte fakta beholder kilden, fordi den dér skelner udsagnene
>   (invariant 7). Noterne »✓ også i …« og »… skriver: …« bliver.

## NOTERET: »Slet helt« i Redaktion når ikke store profiler i prod — åben backlog (2026-11-18)

> - **Målt i ceremonien 18/11:** `authenticated` har `statement_timeout` 8 s. 963 (1118 steder) gav gentagne
>   57014 i Redaktion; via runnerens `slet` (samme RPC, 90 s) tog sletningen 3,7 s efter en forhåndsvisning i samme
>   transaktion, 940 (1132 steder) tog 16,4 s. Første forhåndsvisning i en kold base tog 7,2 s eller ramte 8 s.
> - **Konsekvens:** brugerfladen siger »Det tog for lang tid — intet er slettet. Prøv igen.«, men et nyt forsøg hjælper
>   ikke for store profiler. Små profiler (≤ ca. 200 steder) gik igennem.
> - **Backlog (ikke besluttet):** gør sletningen hurtig nok til 8 s (profilér planen/låsene for store profiler), eller
>   giv sletningen en vej med længere loft, der bevarer rollegate og forhåndsvisningens hash (fx en server-side
>   funktion med egen timeout). Indtil da: store profiler slettes med runneren efter runbooken.

## BESLUTTET: record_persona's prod-DDL tager personsletningen med, sletter note 72 og spærrer fortrydelse af legacy bredt (2026-11-18)

> - **Personsletningens kode i samme DDL.** Prod-DDL'en er halen af `db-migrations.sql` fra »Fuld personsletning
>   (2026-11-14)« til filens slutning plus `db-rls.sql`, i én transaktion. Den indeholder #369/#377/#380 før
>   record_persona's blok.
>   - *Hvorfor:* main indeholdt allerede koden. Kun vores blok ville kræve en særlig rls-fil, fordi grenens
>     `db-rls.sql` nævner sletningsfunktioner, som prod ikke havde. Rebasen på #380 fik udbakkens sikkerhedsrettelse
>     med.
>   - *Fravalgt:* at vente på personsletningens egen ceremoni (forsinker Henrik og Iven) og en blok-kun-DDL (skrøbelig).
>   - *Konsekvens:* »Slet helt« virker i prod, men må ikke bruges før personsletningens Task 13, som nu er ren data.
> - **Note 72 slettes i DDL-transaktionen.** Note 72 hænger på family 54, som ikke findes. Den slettes efter halen og
>   rls, under db-verify's polymorf-forbetingelse: præcis ét fund, og præcis én række slettes. Uden den fejler
>   personsletningens db-verify i prod. Opfylder projektejerens afgørelse fra 2026-11-14 (personsletningens plan,
>   Task 13).
> - **Bred spærring af legacy-fortrydelse.** `legacy_withdrawn` kan ikke fortrydes, når personen har en record-binding
>   i samme kilde, uanset status (`NARRATIVE_LEGACY_RECORD_BINDING_EXISTS`). Legacy-fortrydelse kræver desuden
>   `READ COMMITTED`.
>   - *Fravalgt:* kun at spærre ved draft/published-binding. Codex viste veje, hvor to tekster ellers bliver synlige.
>   - *Codex' fund om den generelle batch-fortrydelse* (en aktiveret batch uden `person_create` kan meldes reversed)
>     rettes ikke her: backlog #381.
>
> Grundlag: spec `superpowers/specs/2026-11-17-persona-for-post-uden-tekst-design.md` §4.5, §6 og §10;
> `database-current-state.md` §32.

## BESLUTTET: fuld personsletning — to sjældne samtidighedsudfald accepteres som »prøv igen«; person-først-trigger på `family_member` er åben backlog (2026-11-17)

> Projektejeren valgte begge anbefalinger efter Task 11's samtidighedstest
> (`tests/sql/test-person-purge-concurrent.sh`, rapport `docs/superpowers/plans/personsletning/task-11-report.md`).
>
> - **R41.** En D-1-skriver (`red_reverse_placement_membership`, `red_slet_medierelation_uden_evidens`) låser sin
>   række, før den åbner sit change_set. Kommer den før sletningen, opstår dens sæt om P først efter sletningens plan,
>   og slutkontrollen afviser med `PURGE_REST: S52`/`S53` i stedet for `PURGE_PREVIEW_AENDRET`. Det er lukket:
>   intet ændres, og nyt forsøg lykkes. Task 12's dialog viser »prøv igen« også ved `PURGE_REST`.
> - **R42.** Indsættes en person i en familie, hvor P er medlem (fx `red_tilfoej_barn(F,P,'plejebarn')`), mens P
>   slettes, tager FK-kontrollen familien før personen, og sletningen tager personen før familien. Én af de to får
>   40P01 (målt: det kan være redaktøren); intet ændres. Samme klasse som den accepterede partner-deadlock i
>   kommentaren ved `private.lock_family_rows`. Ingen af de syv på slettelisten er barn i en familie (målt 17/11).
> - **Backlog:** en `BEFORE INSERT`-trigger på `family_member`, der tager `person FOR KEY SHARE` før RI's
>   familietjek, fjerner cyklussen for alle skrivere, også partnertilfældet. Afprøvet kun i en testbase (sletning
>   først → sletningen lykkes, skriveren får FK-fejl). Den ændrer en global skrivevej og laves som egen opgave med
>   egen review og låsetest.

## NOTERET: 1939-teksterne til Emeke, Henrik, Claus og Iven — målt, to åbne backlog-punkter (2026-11-17)

> Afløser backloggen fra 2026-11-16 nedenfor efter en læse-kun måling i prod 2026-11-17. Ingen prod-ændring.
> Projektejeren vil kunne rette alle fire, men ikke nu.
>
> - **Læserne ser intet forkert.** 598 (Iven) og 603 (Henrik) er trukket tilbage (`legacy_withdrawn`, 6d-2b). 602
>   (Emeke) og 604 (Claus) har hverken legacy-publicering eller record-binding, så biografigaten
>   (`person_daa_narrative_publication_allowed`) afviser dem. Det gælder også, hvis 933/935 publiceres fra Sammenlign,
>   for `red_publicer_personer` ændrer kun `person.staged`. Backloggens skridt 1 (træk 602/604 tilbage) har derfor
>   intet at virke på. Alle fire er linket med `samme_som` og vises med 2018-20's tekst: 929 → Iwan (44), 933 → Emeke
>   (43), 934 → Hinrich (2), 935 → Nicolaus (13). Ingen af dem har i dag en egen 1939-tekst.
> - **Backlog 1 — Henrik og Iven bindes til deres egne poster (åben, kræver spec).** Henriks (`record-e63debca…`,
>   s. 498-499) og Ivens (`record-9db9004f…`, s. 499, »Hr. Iven, solgte 1352 …«, ca. 1.100 tegn) poster er hele og
>   ubundne. Den generelle writer (`red_upsert_person_narrative_record`) afviser dem i dag med
>   `NARRATIVE_RECORD_IDENTITY_REQUIRED`: posterne har klausuler, men ingen persona, identitet eller placement. Dosos
>   (930) post har heller ingen placement; den blev bundet ved kontrakt-cutover 2026-09-06 (`existing_exact_binding`),
>   og den vej findes ikke længere. Bindingen går gennem de eksisterende writere (6b's persona, 6c-1's identitet,
>   6d-1's placement, derefter teksten) i en lille prod-ceremoni med dump. Ingen ny mekanisme. Roadmap: trin 6,
>   legacy-afvikling af 6d-2b's tilbagetrækninger.
>   *Rettet 2026-11-17 (samme dag):* »ingen ny mekanisme« holder ikke. 6b's persona-writer
>   (`write_publication_persona`) kræver en publiceret binding på posten, og 6d-1 placerede ingen poster uden trykt
>   løbenummer. Projektejeren valgte vej A: en ny, generel elementoperation for en helpost uden aktiv tekstbinding,
>   identitet og placement via kortark, og en kladde fra bogposten, som projektejeren selv retter og publicerer.
>   Spec: `superpowers/specs/2026-11-17-persona-for-post-uden-tekst-design.md`.
>   **Lukket 2026-11-18:** i prod via `record_persona` (PR #382, `database-current-state.md` §32). Henrik og Iven har
>   deres egen publicerede 1939-tekst. Den generelle batch-fortrydelse er sat i backlog som #381.
> - **Backlog 2 — manuel grænse- og tekstoverstyring (til overvejelse, ikke besluttet).** Claus' post
>   (`record-c0e8f5ad…`) er afkortet: den slutter »… og var da Vidner Hr. Henrik«, og resten, »Reventlow og Otto
>   Reventlow. — Sønner: IV C.«, ligger i hullet mellem posterne (tegn 8464-8542 i Calamari-teksten). Emeke har ingen
>   egen post; hans sætning står sidst i Volrads post (`record-5248d804…`), hvis publicerede tekst 601 bærer den.
>   Begge er grænsefejl, og der findes ingen writer, der flytter grænser (decisions 2026-11-10). Projektejeren ønsker,
>   at det senere overvejes, om redaktøren manuelt kan angive en posts præcise placering i kilden (side og tegnspænd)
>   og dermed rette en grænse eller give en person en tekst som Emekes. Mekanismen skal bevare den gamle grænse i
>   historikken, gøre afhængige klausuler, tekster og bindinger forældede på synlig vis og være editionsneutral. Det
>   er en ny permanent mekanisme og kræver derfor en beslutningspost og roadmappets adgangskrav, før den planlægges.
>   Den kan også dække de 6 grænsefejl fra 6d-2b (decisions 2026-11-10).

## AFLØST 2026-11-17 (se ovenfor): Emeke, Henrik og Claus (1939-10/11/12) bærer Hartvigs tekst, åben backlog (2026-11-16)

> Fundet under afstemningen af 1939 og 2018-20 (`reviews/match-1939-2018-20-2026-11-16.md`). Projektejeren valgte
> at parkere rettelsen. Læserne er ikke berørt: posterne er staged, og de forkerte tekster er aldrig publiceret.
>
> - **Fejlen:** narrativ 602 (Emeke, 933), 603 (Henrik, 934) og 604 (Claus, 935) indeholder alle slutningen af Hr.
>   Hartvigs tekst (1939-8, s. 497): »Medgift, staaende i Techelsdorf, nævnes 1353, men var død 1356. Søn: IV A.«.
>   603 er trukket tilbage (legacy `withdrawn`). 602 og 604 er aldrig publiceret. Personernes fakta (navn, titel,
>   død) er rigtige.
> - **Link:** 933 → I-15 og 935 → I-11 (change_set 4426), 934 → I-10. Posterne må ikke publiceres fra Sammenlign,
>   før de forkerte tekster er væk.
> - **De rigtige tekster findes i kildelaget** (`private.source_record_occurrence`):
>   - Claus har sin egen post (s. 499, `phase-a:record-c0e8f5ad…`): »Hr. Claus, var 1320 Foged hos Grev Johan
>     III …«.
>   - Henrik har sin egen post (s. 498, `phase-a:record-e63debca…`): »Hr. Henrik, var 1325 Ridder …«.
>   - Emeke har ingen egen post. Hans sætning »Emeke, nævnes 1338, medbeseglede 1365 Forliget i Kolding …« står
>     sidst i Hr. Volrads post (s. 498, `phase-a:record-5248d804…`). Det er en grænsefejl som i
>     `detect_boundary_defects_1939.py`.
> - **Rettelsen** skal gå gennem tekstbindingskæden (trin 6d), ikke gennem redaktørfladen, og planlægges efter
>   genimport-dokumenterne:
>   1. Træk 602 og 604 tilbage.
>   2. Bind Claus' og Henriks egne poster til 935 og 934.
>   3. Afgør Emeke: skil sætningen ud af Volrads post, eller lad ham stå uden egen tekst. Volrads publicerede
>      narrativ 601 bærer i dag også Emekes sætning.

## BESLUTTET: »Sammenlign udgaver« får fire afgrænsede rettelser som legacy-afvikling, ikke ny matcher (2026-11-15)

> Projektejeren valgte (a) efter et review af `/redaktion/sammenlign`: efter de åbenlyse matches står en rest, hvor
> det rigtige match ikke foreslås, og der er ingen måde at finde det på.
>
> - **Roadmap:** midlertidig legacy-afvikling under trin 5/6 (#151 »én identitetsvej«). Formålet er at gøre den
>   resterende 1939↔2018-20-afstemning færdig med den flade, der findes; ingen ny permanent overflade og ingen
>   omprioritering.
> - **Indhold (kun web-laget, ingen DDL, ingen ændring af `@daa/core`-matcheren):** (A1) »Find modpart«-søgning på
>   hele den anden side; (A2) svage forslag kan vises for alle personer; (A3) afviste par holdes ude af matcherens
>   1:1-tildeling, kandidater under tærsklen pga. 1:1-tildelingen vises stadig, og en kandidat der allerede er matchet
>   med en anden person mærkes og sorteres sidst (skjules ikke — fail-open); (A4) en person hvis kandidater alle er
>   afvist, får status »ny« og egen fane i stedet for at stå som »X = (ukendt)« under Bekræftede.
> - **Sideeffekt (bevidst):** en person er nu afklaret, så snart den har et `samme_som`-link til den anden side —
>   uanset om linket er lavet i arbejdslisten, i »Find modpart«, i persondetaljen eller af importkæden. Før talte kun
>   links til matcherens egne forslag, så tallene på arbejdslisten flytter sig på rigtige data.
> - **Retning (projektejerens regel, tilføjet samme dag):** *(Ændret 2027-01-01: personens egen post går forud, R39-20.)* den ældre udgaves person foldes altid ind i den nyere, så
>   den nyeste udgaves profil forbliver synlig — uanset hvilken udgave der er valgt. Før sendte siden den valgte
>   udgaves person som alias, og standardvalget er den nyeste udgave, så 2018-20-profilen kunne foldes væk
>   (relation 2751). `red_samme_som` vælger kun selv retning, når data er entydige; for alle 47 par i gennemgangen
>   15/11 var de ikke. Kan udgaven ikke afgøres for begge personer, gælder den valgte side som før.
> - **Født efter den ældre udgave (projektejerens regel, 2026-11-16):** en person, der er født efter den anden
>   udgaves årstal, kan ikke stå i den og er eksklusiv for sin egen udgave. Reglen gælder kun sammenligningen af
>   1939 og 2018-20. Får andre bøger personer, kan det forholde sig anderledes, så koden gør intet, når flere end
>   to udgaver har personer og årstal. Reglen tages op igen ved næste bog (fail-open). Det samme gælder personer koblet til
>   hende som indgiftede ægtefæller uden eget bognummer. De holdes ude af både arbejdslisten og »Find modpart«.
>   - **Mekanik:** den sker med flaget `udenforMatchning`, som også holder den fynske linje ude, og sættes af den
>     rene `markerFoedtEfterAndreUdgaver` i `@daa/core`. Det er et forfilter og ingen ændring af matcherens
>     scoring.
>   - **Årstallene** kommer fra `source.aar` og er ikke hårdkodet. Et ukendt fødselsår, eller et år med kun en øvre
>     grænse, udelukker aldrig (fail-open).
>   - **Ægtefæller** arver flaget efter den eksisterende regel: kun når alle partnere er udelukket. Efter arven
>     vurderes en indgiftet ægtefælle også på sit eget fødselsår, så en ægtefælle født efter 1939, gift med en fra
>     før, også holdes ude.
>   - **Målt på prod 16/11:** 68 personer rammes: 44 født efter 1939, 23 indgiftede ægtefæller til dem og 1
>     indgiftet ægtefælle, der selv er født efter 1939. Ingen eksisterende `samme_som` berøres. Alle 7 levende
>     2018-20-personer uden for reglen har et fødselsår før 1940 og kan stå i 1939 som børn.
>   - **Sideeffekt:** »Find modpart« foreslår heller ikke længere den fynske linje.
> - **Fravalgt her:** familiesignal, ord-for-ord-navnelighed og bløde årstalsgrænser i matcheren. Det er
>   matcherudvikling og hører i den fælles identitetsvej (`packages/identity-candidates`), hvis det tages op.
> - **Færdigbevis:** web-testene dækker de fire tilfælde; projektejeren afprøver resten af listen i preview.

## BESLUTTET: mobil web — én række og en menu på telefonen; ingen bundfaner i fase 9 (webredesign fase 9, 2026-11-15)

> Projektejeren sprang spørgsmålene over og godkendte planen
> (`docs/superpowers/plans/2026-11-15-webredesign-fase9-mobil-web.md`; Codex-review afvejet af Opus).
>
> - **Smal skærm = `(max-width: 720px)`** (`useSmalSkaerm`), samme grænse som stamtræ, søgning og slægtskab.
> - **Sidehovedet på telefonen** er én række: forsiden, »Din plads« og en menuknap. Søgefelt, hovedmenu, login og
>   Redaktion ligger bag knappen. Går man Menu → Slægter, bliver menuknappen slægtsvælgerens åbner.
> - **Personsidens handlinger** står under navnet på telefonen (tegningen »Mobil – personside«), portrættet som
>   miniature ved navnet. Billedteksten står i lysboksen. Bred skærm er uændret.
> - **»Del«** bruger telefonens delemenu (`navigator.share`) kun på smal skærm; bred skærm kopierer, også i browsere
>   der kan dele.
> - **Felter ≥ 16 px** på telefonen (iPhone zoomer ellers ind), afgrænset til læserfladen med `data-flade="laeser"`,
>   fordi `base.css` også gælder redaktionen.
> - **Fravalgt i fase 9:** bundfaner, »Min plads«, »Indtast kode« og »LOGGET IND« fra tegningen »Er vi i familie?
>   (mobil)«. De afhænger af ubyggede dele. Link-forhåndsvisning pr. person kræver servergengivelse.
> - **Designtouren er ikke en telefon:** den ser, at et felt er under 16 px, men ikke selve zoomet, og den kan ikke se
>   Safaris værktøjslinje. Vercel-preview på en rigtig iPhone er en del af færdigbeviset.
> - **Portrættets billedtekst** står i 12 px under navnet ved miniaturen (slutreview: lysboksen viser ikke
>   institutionen som reserve, og kilder skal vises).
>
> **NOTERET (backlog, fra Fable-slutreviewet af PR #354, alle »minor«):**
> - Fanetitlen ryddes ikke ved skift til `/redaktion`; redaktionsfanen kan beholde læsersidens personnavn.
> - Bogmærkeknappen står over »Vis i stamtræet« for indloggede på telefonen; planen satte den primære handling først.
> - Menuknappen viser tre streger, ikke kryds, efter Menu → Slægter, selv om den er `aria-expanded` (brug
>   `mobilAaben || menuAaben` til ikonet, `Sidehoved.tsx`).
> - Fanetitlen mangler første persons navn, når »Det er mig« er forvalgt i »Er vi i familie?« på telefonen
>   (`Folgesvend.tsx` bruger kun adressens a/b; `RelateView.tsx` forvælger `meId`).
> - Dobbelttryk på »Del«: andet `navigator.share` afvises med `InvalidStateError` og falder til kopiering bag
>   delemenuen (`delLink.ts`; behandl som »afbrudt« eller spær knappen under deling).
> - Designtourens bredde-trin `a-personside-udgave` klikker efter position (etiketten fik sidetal).

## BESLUTTET: personsidens slægtskab som kontekst; intet »Uenige kilder«-mærke (webredesign fase 8, 2026-11-14)

> Projektejeren godkendte planens valg 1-10 (»ja, punkterne er ok«) og valgte (c) for »Uenige kilder« uden måling
> (»Vi springer målingen over, vælg (c)«). Plan: `docs/superpowers/plans/2026-11-13-webredesign-fase8-medlemslag.md`.
>
> - **Linjen over navnet** beregnes ud fra »Det er mig«, ikke ud fra login, og står uden navn: »Din tipoldefar«.
>   Uden »Det er mig« vises intet.
> - **Indgiftede kommer med:** »Gift med Christian Reventlow, din onkel«. Den nærmeste blodslægtning blandt
>   fokuspersonens ægtefæller vinder. Usikkerheden sidder på blodsforbindelsen, ikke på ægteskabet. Min egen
>   ægtefælle hedder »Din ægtefælle«, også ved fætter-kusine-ægteskab.
> - **Ikke med:** svigerfamilie gennem min ægtefælle og slægt gennem to giftermål. Det hører til »Er vi i familie?«.
> - **Usikkerhed med ord (invariant 7):** »Sandsynligvis …« og »Omstridt: …« samt »· bekræftet ad en anden linje«.
> - **Aldrig »dobbelt« på personsiden.** Ordet og sikkerheden kommer fra den nærmeste linjes egne `d1`/`d2` og
>   konfidens. »Se alle N veje« fører til »Er vi i familie?«.
> - **Ingen forbindelse** hedder »Aarbogen viser ingen fælles ane med dig«, ikke »intet slægtskab«, fordi
>   svigerfamilie bevidst ikke undersøges.
> - **Dybe led:** ordene følger `relationshipLabel`. Fra 5 led står der »din ane, N slægtled tilbage« og
>   »din efterkommer, N slægtled frem«.
> - **POC-reglen for levende** kræver ingen kode: en levende »mig« findes kun i redaktionens model.
> - **»Uenige kilder« (valg c):** intet mærke. Noten »DAA 1939 skriver: …« på faktalinjen er nok. Lighedsreglen
>   (`factEquality.ts`) er forsigtig, så et mærke kunne ramme rene stavemådeforskelle. Målingen blev ikke kørt.
>
> **NOTERET (backlog):** »Er vi i familie?« viser »Dobbelt …« med kun repræsentantens konfidens. Den kan også slå
> linjer med modsat retning sammen under én etiket (»Onkel & nevø«), fordi `mergeSameDistanceLines` grupperer efter
> etiket (`packages/core/src/relationship.ts`; Codex-review 13/11). Personsiden er bygget uden om svagheden; selve
> finderen er ikke rettet.

## BESLUTTET: fuld sletning af en personprofil uden rest — design godkendes (2026-11-14)

> Projektejeren vil kunne slette en fejlprofil (fx 1791 »fyenske Rytterreg.)«), en testperson eller en GDPR-slettet
> person helt. Der må intet stå tilbage om personen, heller ikke en indholdsløs slettelinje.
>
> - **Afgør** den åbne post »hvad skal en person-sletning gøre ved `source_persona_identity`?« (2026-08-20)
>   **imod** dens anbefaling (tombstone + udtømning): hård sletning.
> - **Undtagelse fra append-only:** den nye `red_slet_person_helt` må slette personens rækker i de låste logs, kun for
>   den markerede person i dens egen transaktion. Triggerne forbliver enabled; UPDATE forbliver forbudt.
> - **Bevares:** bogens lag (source records, personas, observationer). Andres historik beholder id-nummeret, ikke
>   indholdet.
> - **Efterlades:** én afgørelse »ikke en person« på personens egne kildepersonas, så de ikke vender tilbage i køen.
> - Design: `docs/superpowers/specs/2026-11-14-fuld-personsletning-design.md`. Den nuværende `red_slet_person` bevares.
> - **Tilføjet 2026-11-14 (projektejerens svar på slettegrafens Q1-Q11):**
>   - **Bogtekst bevares.** Bogtekst med personens navn bliver stående i fælles genimportkvitteringer, i andres
>     narrativhistorik, i et delt medies titel og i vielsesfakta i bevarede familier. »Indholdet« i beslutning 3 er
>     personens egen profil.
>   - **Advarsel, ikke blokering:**
>     - en genimportkørsel, der ikke længere kan fortrydes
>     - en `passed` kontrolkørsel, der bliver `failed`
>   - **Manuel kontrol.** Fritekster hos andre vises til kontrol og blokerer ikke.
>   - **Personens egne familiebindinger** til en bevaret familie slettes.
>   - **»Ikke en person«** får version n+1, så gamle versionshenvisninger fejler synligt.
>   - **UPDATE i de låste logs** forbliver forbudt uden undtagelse.
>   - **Låseorden.** Kildelåsen tages eksklusivt og tidligt (rettet fra specens første udgave).
> - **Tilføjet ved plan v2.1 (planreview af v2):**
>   - **Eksistensvagt** (godkendt af projektejeren frem for minimumsløsningen). En ny, permanent vagt på seks kernetabeller (`fact`, `note`, `narrative`, `story`,
>     `suggestion`, `relation`) afviser rækker om en person eller familie, der ikke findes. Fakta-mål kommer med i den
>     eksisterende relationsvagt.
>   - **Fortryd afviser døde links.** En fortrydelse, der ville genskabe et link til noget, der ikke findes, afvises
>     overalt.
>   - ~~Skrivepause~~: **trukket tilbage** samme dag. Den stærkere lås gav deadlock mod almindelige redaktørskrivninger
>     (delta-review D-1). Andre redaktører skriver videre under en sletning.
>   - **Fakta-slettevagt.** Et faktum kan ikke slettes, så længe der er evidens på det (som relationer i dag). Det
>     er den anden halvdel af eksistensvagten.
>   - **Reviewbudget overskredet.** Ud over to fable-runder og én smal Opus-review kommer en låse-spike med
>     go/no-go (plan Task 0), fordi tre reviews hver fandt nye låsecykler.
> - **Backlog (fra delta-review):** en fortrydelse af »opret person/familie« kan efterlade rækker fra senere sæt.
>   Den mangler en vagt på personens og familiens side. Den modsatte retning af fortryd-tjekket mangler også: en
>   fortrydelse, der sletter en person, familie eller et medie, kan efterlade døde links hos andre.
> - **Backlog (Q11):** 26 personer, der før er slettet med `red_slet_person`, har stadig en fuld kopi i historikken.
>   En engangsoprydning med sit eget preview ligger uden for denne bygning.
> - Plan v2 og slettegraf: `docs/superpowers/plans/2026-11-14-fuld-personsletning.md`,
>   `docs/superpowers/plans/personsletning/`.

## NOTERET: 40 nummererede 1939-børn uden forældreled, åben backlog (2026-11-14)

> Måling 2026-11-14 (læse-kun: anons data fra prod, plus post→person fra en prod-kopi af 13/11). 211 af 567
> placerede 1939-personer har intet eget barneled:
> - **141** har forældre gennem en sammenfoldet 2018-20-person (`samme_som`). Læseren viser dem allerede.
> - **18** står i tillægget s. 91-92 (Reventlow'er, bogen ikke kan henføre). Ingen forældre at forvente.
> - **12** har intet løbenummer (linjehoveder og nævnte forfædre, s. 7-39 og 87).
> - **40** er nummererede børn i en børneflok, men har intet forældreled og ingen sammenfoldning. De fleste er
>   6c-/6d-personer (17xx-18xx) uden egen narrativbinding, flere uden navn (jf. 13 navneløse). 20 af de 40 har
>   søskende med led på samme side, så familien kan sandsynligvis aflæses (fx 1759/1760 → familie 380, 1780 → 472-476, 1800/1801 → 692). 1770
>   Hartvig (s. 13 nr. 7) hører hertil.
>
> Leddene kom fra udtrækkets `_link_foraelder_nr` (356 poster = 567 − 211). 6d-3 lod 1939's 4 børneforslag stå
> `proposed` (`relation-child-v1` kræver koordinater, se 6d-3-afsnittet). Projektejeren afgør, om de 40 rettes som
> redaktørarbejde (kort pr. barn, som 6d-3's D-kort) eller som et trin på roadmappen.

## LØST: falsk »formodet« på 1939-forældreled — 28 rettet, 2 bekræftet af bogen (2026-11-13, afsluttet 2026-11-14)

> **Udfald 2026-11-14:**
> - De 28 1939-led blev tjekket på sidebillederne. Ingen af dem har »?«, »(?)« eller »formentlig« i bogen.
> - Flaget kom fra udtrækkets `usikker`, som handler om OCR-tvivl om navne og datoer, ikke om slægtskab. De 5 fra
>   `flyt_boern_moerloes_familie` bar flaget med fra importen; rettelsen flyttede kun leddene.
> - Leddene er sat til tom konfidens (`NULL`), som de andre barneled. Det skete med redaktørhandlingen
>   `red_set_familie_konfidens`: ét change_set pr. led, 4245-4272.
> - Runner: `~/.private/5ab-overfoersel/41-formodet-1939.sh` (sha `15899c05…`), øvet på en kopi af prod-dumpet.
>   Kvitteringerne: `FMD_MAAL_OK`, `FMD_APPLY_OK`, `FMD_VERIFY_OK` (`0,28,0,2,2,0`).
> - Anon ser nu kun de 2 led i familie 38 som `formodet`. 1347 (= 458) er tom.
>
> **Afklaret og tilbage:**
> - 79 og 80 (2018-20, linje I nr. 47/48): projektejeren har tjekket 2018-20-bogen 2026-11-14. Der står »?« ved
>   begge, så de forbliver `formodet`.
> - Det omvendte tjek af bogens markører er gjort 2026-11-14 på sidebillederne af alle 92 stamtavlesider. Der er
>   10 »?« i alt, de samme som OCR-lagene (`raw.txt` og Calamari) viser; 5 af dem gælder slægtskab, resten datoer,
>   et andet ægteskab og bisætninger. Ingen af de 5 har sit eget 1939-forældreled, så der er intet 1939-led at flage:
>   - s. 13 nr. 6 Margrethe (959) og nr. 7 Hartvig (1770). 959 er foldet sammen med 80. Leddene 79/80 i familie 38
>     (forælder 66 Hartwich) er `formodet`: præcis de to søskende, som 1939 sætter »(?)« ved. Det taler for at beholde
>     dem. 1770 er ikke foldet sammen med 79 (mulig manglende `samme_som`; projektejeren har noteret det, uden for denne opgave).
>   - s. 34 nr. 1 Magdalene (1033), foldet sammen med 169. 169's led (familie 128) er tomt. Projektejeren
>     2026-11-14: 2018-20 har intet »?« ved hende, så den nyere udgave har afklaret 1939's tvivl; leddet forbliver tomt.
>     Princip: en senere udgave uden markør afklarer en tidligere udgaves »(?)«.
>   - s. 37 nr. 5 uden navn (1780) og s. 19 »En Sønnesøn (?)« Henning (1849): intet led og ingen navngiven tvivl at
>     flytte.
>
> **Oprindelig note (2026-11-13):**
>

> Projektejeren bemærkede, at person 458's forældre står som »formodet«, selv om de er sikre.
>
> **Årsag:**
> - 458 (2018-20) er foldet sammen med 1939-posten 1347. Dennes forældrelink i familie 617 har `konfidens='formodet'`.
> - Læseren viser det svageste af de sammenfoldede led (invariant 7).
> - `load_daa.R` (ca. linje 936) sætter `formodet`, når udtrækket har `usikker=true`. Det skulle afspejle bogens »?«
>   foran nummeret eller »(?)« efter det.
> - Posten (PDF 580, trykt s. 74, nr. 3) har ingen »?« i nogen af OCR-kørslerne, så flaget stammer ikke fra bogen.
>
> **Omfang:**
> - 30 `family_member`-rækker har `formodet`. 5 af dem kommer fra rettelsen `flyt_boern_moerloes_familie`, de 25 andre
>   fra importen.
> - 39 af 1939-udtrækkets poster har `usikker=true`.
>
> **Slutkriterium:**
> - Hvert af de 30 links er tjekket mod bogens markør, og listen er vist for projektejeren.
> - Links uden markør i bogen er rettet sporbart, enten via redaktørvejen eller via en lille ceremoni med historik.
> - Links med markør bevares som `formodet`.
>
> Tages efter 6e-2.

## NOTERET: 2 staged 1939-poster får ikke læsbar etiket i 6e-2, åben backlog (2026-11-13)

> 6e-2's ceremoni springer 2 publicerede kilde 3-bindinger over. De tilhører personer, der endnu ikke er offentlige
> (staged), og ingen af dem har placement. Revalideringen afviser dem (`NARRATIVE_RECORD_PUBLICATION_POLICY_BLOCKED`),
> og 6d-1's ceremoni springer dem over efter samme kriterium.
>
> - De beholder `record-<uuid>` og PDF-siden i `citation_label`.
> - Læseren ser dem ikke i dag.
> - **Slutkriterium:** når en af dem bliver offentlig, skal dens binding have den læsbare etiket, enten ved samme ceremoni
>   eller ved en revalidering efter `narrative_record_wanted_labels`.

## BESLUTTET: 6e-2's kildeetiket — hver bog sin egen opslagsnøgle med linjens navn, 1939 med trykte særtryksider; sidekortet er en lille profil som data (2026-11-13)

> Projektejeren, før 6e-2's plan. Detaljer og målinger: `docs/superpowers/specs/2026-11-12-trin6e-laeserflade-design.md` §12.
>
> 1. **Hver bog beholder sin egen nøgle.** 2018-20's postetiket »V-1« er uændret. Bogen henviser selv sådan:
>    »se III. Den mecklenburgske linje, nr. 58«. 1939 får »IV, nr. 3« med siden i kildeangivelsen
>    (»DAA 1939, s. 49 · IV, nr. 3«), fordi 1939 kun henviser med sidetal (»se S. 75«).
> 2. *(Afløst 2026-12-23: kun navnet, undtagen i kildehenvisninger og ved forveksling.)* **Linjens navn vises altid med romertallet.** Romertallene betyder forskellige linjer i de to bøger: IV og V er
>    byttet om.
> 3. **Tvetydighed accepteres (valg A).** 87 grupper med 194 af 528 placements deler etiket. Side og navn identificerer
>    personen, og poster holdes adskilt på id.
> 4. **Sidetal er særtrykkets trykte sidetal, ikke PDF-siden.** Kortet er fastlagt af trykkeriets arksignaturer og
>    bekræftet af bogens gensidige krydshenvisninger.
>    - Det ligger som data på kilden med én omregningsfunktion. Det er en lille udgaveprofil og justerer 6e-spec'ens
>      §1.3 (»ingen ny udgaveprofil«).
>    - PDF-siden bevares som anker. Ingen påstande eller citationer ændres; kun projektion og genpublicerede etiketter.
> 5. **Linjeskemaets etiketter rettes til bogens ordlyd i 6e-2's ceremoni:** Ziesendorf, »I.«, »VI.« og
>    stammeafsnittenes »A.« og »B.«. Stammeafsnittenes etiket er f.eks. »A, nr. 2«.
> 6. **2018-20's sidetal er allerede trykte sider** (stikprøve: Conrad V-1 på s. 201). 2018-20 får intet sidekort.
>
> **Slutreview (2026-11-13):**
>
> - **Linjelisterne samles pr. kanonisk linje (projektejeren).** Slægtens forside, søge- og kortchips, bogmærkegrupper
>   og »N linjer« viser hver linje én gang på tværs af udgaver. Antal = distinkte personer i alle udgaver; stamfaderen
>   tages fra nyeste udgave med rækker i linjen. Visningen pr. udgave i personens hoved og »Kilde i Aarbogen« er
>   uændret (klientens I-1).
> - **Accepteret overgang (projektejeren).** Før DDL viser 26 1939-legacy-personer med kode VI et løbenummer som
>   bognummer (fx 1437: »VI. Den fyenske Linje, nr. 514«). Ceremonien gør dem til placement. Klient-deploy, DDL og
>   dataceremoni køres derfor samme dag (klientens I-2).
> - **Åben backlog: `citation_label` uden binding.** En post uden binding og uden accepterede ankre får nu udgaven som
>   `citation_label` i stedet for NULL. Et udkast i Redaktion stopper derfor ikke længere på NOT NULL; før var det en
>   implicit vagt. Åbent: en eksplicit vagt i draft-writerne eller en accept af den nye adfærd (DB-review M5).
> - **Trykt side følger koordinatrækkens gate (merge-review m5, 2026-11-14).** `printed_page` vises for de rækker,
>   kalderen må se: gæsten kun for offentlige personer, redaktøren også for levende, private og staged (#342, decisions
>   2026-11-13). DB-reviewets parkering af Codex #1 begrundede det med »kun allerede offentlige personer«; det gælder
>   kun gæsten. Ingen ny eksponeringsklasse: siden er bogens trykte side for en post, redaktøren allerede ser.
> - **I prod 2026-11-14** (`database-current-state.md` §30, [færdigbevis](evidensbaseret-genimport/laeserflade-6e2-prod.md)).

## BESLUTTET: redaktøren læser levendes biografi som kladde; udgivelsesreglen røres ikke (2026-11-13)

> Retter pkt. 1 i posten nedenfor (»narrativernes udgivelsesregel ... får en redaktør-gren«). Udgivelsesreglen kan ikke
> få en redaktør-gren: `publication_allowed` (personen afdød, ikke privat, ikke staged, og narrativet ikke privat) er
> bagt ind i den hash-bundne udgivelsestilstand, så en levende persons biografi kan aldrig udgives — med vilje, så den
> aldrig når gæster. Målt på stand-in ≈ prod: 79 ikke-offentlige personer, 56 med biografi, 46 som kladde.
> Projektejeren valgte:
>
> 1. **Kladden vises for redaktøren, mærket.** Personsiden henter, kun for en redaktør og kun for medlemmer gæster
>    ikke kan se, posterne fra den eksisterende redaktør-RPC `red_person_narrative_records` (kladde, udgivet eller
>    forældet-udgivet, med tekst) og viser dem med mærkatet »Ikke udgivet — kun synlig for redaktionen. Kilde:
>    <udgave, side>«. Ingen databaseændring; `person_daa_narrative_publication_allowed` og de offentlige biografi-RPC'er er
>    uændrede.
> 2. Fakta for levende forbliver uden henvisning til bogens post (den følger narrativets udgivelse); familiekilder
>    ligeså. En redaktør-RPC med posthenvisning for fakta blev fravalgt (større, ny overflade).

## BESLUTTET: POC'ets regel for levende: kun redaktionen ser dem; »Det er mig« i to trin; lukker webredesignets åbne punkt 2 og 3 for POC'et (2026-11-13)

> Projektejeren (fase 8): »De levende kommer også med i POC. Jeg er redaktør i dette POC og jeg skal kunne se dem. De
> levende skal bare ikke vises, hvis man ikke er logget ind som bruger.« Derefter valgt: kun redaktørerne ser alt på
> alle; »lav dette til poc, og noter at vi senere skal tage stilling til hvad brugere skal kunne se og på hvilke
> niveauer«.
>
> 1. **Levende i POC'et:** gæster og almindelige indloggede brugere ser ingen levende, private eller staged personer
>    (uændret). Redaktionen ser alt. Tabellerne gør det allerede (`redaktion_read`); det, der mangler, er de
>    SECURITY DEFINER-funktioner bag personsiden (biografi, fakta, familiekilder, kildekoordinater) og narrativernes
>    udgivelsesregel, som i dag kun viser offentlige personer uanset rolle. De får en redaktør-gren
>    (`current_rolle() = 'redaktion'`); gæsternes og brugernes regler røres ikke.
> 2. **Følger:** præsenslisten og slægtskab med levende er kun for redaktionen i POC'et. »Min plads« (at styre en
>    levende persons synlighed) udskydes, til brugere kan se levende.
> 3. **»Det er mig« i to trin:** selverklæret er nok til slægtskab som kontekst (vises kun for personen selv);
>    »Min plads« kræver redaktionens godkendelse. Accepterer foreningen POC'et, skal bekræftelsen kunne kobles til et
>    medlemsregister.
> 4. **Senere stillingtagen (backlog):** hvad almindelige brugere skal kunne se af levende og på hvilke niveauer
>    (det todelte lag med grundniveau og ekstra deling fra 2026-11-12 pkt. 8, børns standard, koden til at finde en
>    levende person), sammenhængen mellem konto og medlemskab, og medlemmer, der ikke selv står i bogen. Invariant 8's
>    forslag til ny ordlyd indføres ikke før da.

## BESLUTTET: »Besiddelser« i læserfladen; godser og stamhuse skilles i data, ikke på siden (2026-11-13)

> Projektejeren (fase 7): »gods« er ikke det bedste ord, og der bør være en adskillelse mellem godser/gårde/steder og
> egentlige majorater og stamhuse — der er sammenhænge, men de er ikke det samme.
>
> 1. **Navnet er »Besiddelser«** i menu, overskrifter, søgning og feed: det, slægten ejede eller besad. Det dækker gods,
>    gård, len og stamhus og svarer til datamodellens rolle »ejer/besidder«. Adresserne følger:
>    `/slaegt/<slug>/besiddelser` og `/besiddelse/<id>`; `/slaegt/<slug>/godser`, `/gods/<id>` og `/soeg?type=godser`
>    omdirigeres eller forstås. Interne navne (`estate`, `EstateItem`) og redaktionen er uændrede.
> 2. **Opdelingen er backlog.** Data skelner ikke i dag: alle ejendomme har `slags = 'gods'` (testudtrækket: 186 af 186);
>    grevskab, baroni og stamhus står kun i navnet (7 i testudtrækket), og hvilke godser der hørte under et stamhus står
>    kun i ejerperiodens fritekst (»lagt under Frisenvold«). Opdelingen kræver (a) et kontrolleret ordforråd for
>    `estate.slags` (gods, gård, len, stamhus, grevskab, baroni …), sat redaktionelt, og (b) en relation »hører under«
>    (ejendom → stamhus, med periode). Det er data, ikke nye tabeller (invariant 2; `majorat` er en `slags`, jf. 2C-1).
>    Siden grupperer først, når data siger det; et gæt ud fra navnets forled er fravalgt.
> 3. **Indtil da vises `slags` ikke** for læseren (den ville kalde »stamhuset Frisenvold« for »gods«).

## BESLUTTET: slægtsvåben — Aarbogen vælger selv tegningen; ingen autorisation, note kun efter behov; lukker webredesignets åbne punkt 5 (2026-11-13)

> Overdragelsens åbne punkt 5 (»grundvåbnet er ikke en autoriseret tegning; godkendes før offentlig brug«) og
> designsystemets heraldik-note byggede på en forkert præmis. Projektejeren: der findes ingen instans i Danmark, der
> autoriserer adelsvåben på den måde. Aarbogen bruger den tegning, den bedst kan lide.
>
> 1. **Ingen godkendelse før offentlig brug.** Grundvåbnet fra designsystemet bruges som slægtens våben på forsiden
>    og i sepia som lille mærke (slægtsbjælke, slægtsregister, personside).
> 2. **Ingen fast kildenote.** Designsystemets »Våben efter DAA 1939« er ikke underbygget og bruges ikke. Noten er
>    valgfri (`SLAEGTER[].vaaben.note` i `web/src/data/nav.ts`) og sættes kun, når der er en konkret grund.
> 3. **Tegningen kan skiftes** ved at lægge nye filer i `web/public/vaaben/`.
> 4. Webbens tekst »Autoriseret våben · Dansk Adels Forenings gældende gengivelse« på våben-siden er fjernet af samme
>    grund.

## NOTERET: datoer sammenlignes som tekst — 2018-20's 59 skrivemåde-forskelle venter på en datobaseret sammenligning, åben backlog (2026-11-13)

> Efter datobindingerne i prod (decisions 2026-11-12, `database-current-state.md` §28) står 59 af 2018-20's fødsler og
> dødsfald `proposed` som `SKRIVEMAADE` (13 fødsler, 46 dødsfald). Målt 2026-11-13 mod importens påstande (modellens
> v2-værdi mod `date_raw` på personens fødsel/død): **alle 59 er samme dato i en anden form**, ingen reel uenighed.
>
> | Forskel | Antal | Eksempel (bogen/modellen → importen) |
> |---|---|---|
> | Importen har sted og/eller markør med | 32 | `24. jan. 1733` → `† 24. jan. 1733 i Kiel` |
> | Et ord om dødsmåden i den ene side | 10 | `faldt 24. okt. 1914` → `24. okt. 1914`; `mellem 1. og 4. juni 1697` → `faldt mellem …` |
> | Alder i stedet for dato | 6 + 1 | `ung.` → `† ung`; `18 måneder gammel.` → `† 18 måneder gammel` |
> | Tegnsætning, parentes, `* og †`, relativ dato | 10 | `-1353` → `(-1353)`; `1684.` → `* 1684`; `15. s.m. s.st.` → `15. s.m.` |
>
> **Konsekvens for læseren:** de 59 datoer vises allerede korrekt; de mangler kun postens koordinat (»DAA 2018-20,
> s. N · <post>«). Det er 59 af ca. 720 fødsler og dødsfald med koordinat.
>
> **Projektejerens valg:** spec'ens del 2 (§4.3, kort over de 59 med eget GO) køres ikke nu. Runneren
> (`38-dato-bindinger.sh`) har ingen del 2-tilstand, så det ville kræve udvidelse, øvelse, review og en ceremoni for at
> sætte koordinater på datoer, der allerede står rigtigt.
>
> **Den bedre vej (backlog):** `private.binding_value_matches` sammenligner datoer som normaliseret tekst
> (`date_raw`), så sted, markør og tegnsætning gør ens datoer forskellige. En sammenligning på datoens indhold
> (`date_min`/`date_max` + kvalifikator, invariant 5) ville fange de fleste af de 59 uden kort og gælder alle udgaver
> (1939 og de næste). Ordene om dødsmåden (`faldt`, `dræbt`, `henrettet`, `dødfødt`) og alderen (`ung`) skal da afgøres
> særskilt: de er oplysninger, ikke skrivemåde. Kræver en lille spec; `binding_value_matches` bruges af flere writere,
> så ændringen skal måles mod alle eksisterende bindinger (ingen må falde ud).

## BESLUTTET: webredesign, runde 2 — hovedside »Værket«, personside med medlemslag, feedet, stamtræet og navigation model 2 (2026-11-12)

> Projektejeren har valgt mellem designvarianterne på canvas'et »Aarbogen – web redesign« (Claude Design) og godkendt
> reviewet i designgennemgangen. Bygger videre på indførslen »webredesign — Aarbogens hovedside over slægtsforsider …«
> samme dato. Overdragelse til kode: `docs/design/2026-11-12-webredesign-overdragelse.md`.
>
> 1. **Hovedside A »Værket«:** søgning på tværs, slægtsregistret, »Nyt i Aarbogen« og feedet. Variant B er fravalgt;
>    dens læsespalte-feed kan genbruges på mobil.
> 2. **Personsiden:** variant A er siden for alle. Indloggede medlemmer får et lag oveni på faste pladser i samme layout
>    (slægtskab som kontekst, bogmærke, fakta med kilde pr. linje); siden skifter ikke layout ved login.
> 3. **Feedet »Et blad, tilfældigt vendt«** er fast del af hovedsiden (på tværs af slægter) og slægtens forside (kun
>    egne). Blandede korttyper, aldrig to ens i træk, intet kort to gange, højst ét »kun et navn« pr. seks kort, kilde på
>    hvert kort, ingen likes eller tællere. Web: knappen »Vend flere« frem for uendelig scroll. Mobil: forsidens
>    hovedindhold.
> 4. **Stamtræet** hører til slægten (`/slaegt/<navn>/stamtrae`) og omtegnes: hele søskendeflokke, alle ægteskaber med
>    navn, børn samlet når bogen ikke angiver ægteskab, usikre slægtskaber med stiplet kant og ord, mangler sagt med ord.
>    Visninger: Fokus, Kolonner, Anespor (web); Fokus, Anespor, Liste (mobil). Swipe kun som supplement til synlige pile.
> 5. **Navigation model 2:** »Slægter« i hovedmenuen er kun en vælger (søg, A–Å, senest besøgt) og fører til slægtens
>    forside. Inde i en slægt navigerer en slægtsbjælke under sidehovedet (Forside · Stamtræ · Præsensliste · Godser ·
>    Våben · Artikler · Skift slægt). Personer, Slægtskab og Historie ligger over slægterne og har ingen slægtsbjælke.
>    Model 1 (todelt megamenu) er fravalgt.
>
> **Åbne punkter fra reviewet (blokerer de nævnte dele):**
> - Linjernes betegnelse afhænger af udgaven (V. linje i udtrækket, II. linje i præsenslisten for den grevelige linje af
>   1673). URL'er bruger faste id'er; overskrifter viser udgavens betegnelse med kilde. Blokerer linjegenveje og
>   linjesider.
> - Arbejdsgang for at bekræfte »Det er mig« mangler. Blokerer slægtskab som kontekst og »Min plads«.
> - Grundlag for grundniveauet for levende (punkt 8 i forrige indførsel), børns standard og forslaget om en kode til
>   at finde en levende person. Blokerer præsenslisten for medlemmer og slægtskab med levende.

## BESLUTTET: webredesign — Aarbogens hovedside over slægtsforsider, navigation efter opgaver, personen får egen side, synlighed af levende i to lag (2026-11-12)

> Projektejeren har taget stilling til otte punkter i designgennemgangen (Claude-dok »Designgennemgang – Danmarks Adels
> Aarbog app«, afsnittet »Beslutninger før redesign«), alle efter anbefalingen. Grundlag: gennemgang af designoplæggene
> (web-v4, følgesvend-v3 m.fl.), af `web/src` og af den kørende webapp med testdata (`web/scripts/designtour/`).
> Beslutningerne styrer det kommende redesign; intet er bygget endnu.
>
> 1. **To niveauer (beslutning 6, tages først):** Aarbogens hovedside på `/` med søgning og slægtskab på tværs og et
>    register over slægterne. Hver slægt får en forside på `/slaegt/<navn>` med våben, indledning, linjer, stamtræ,
>    præsens og godser. Personer og slægtskab ligger over slægterne med én adresse pr. person. Strukturen indføres nu,
>    selvom kun Reventlow findes; hovedsiden viser registeret med én slægt og fører videre.
> 2. **Forsiderne (1):** hovedsiden får søgefeltet på tværs, slægtsregistret, »Nyt i Aarbogen« og feedet på tværs;
>    »Er vi i familie?« er en indgang, ikke det dominerende. Slægtens forside får våben, indledning og linjer, indgange
>    til stamtræ, præsensliste, godser og artikler, »Redaktionen foreslår« og slægtens eget feed. De fire ens personkort
>    på den nuværende forside udgår.
> 3. **Navigation efter opgaver (2):** slå en person op · er vi i familie? · gennemse slægten · læs historien. Menuen
>    kan klikkes og bruges med tastatur, ikke kun åbnes ved hover. Punkter, der ikke er bygget, vises ikke som »kommer«.
> 4. **Personen får egen side (3):** `/person/:id` bliver en selvstændig side over slægterne; panelet i stamtræet
>    bliver en genvej til den. Det er en ny permanent læserflade.
> 5. **Mobil web (4):** simpelt læselayout, så personside, søgning og slægtskab kan læses på telefon, også fra et
>    delt link.
> 6. **Præsenslisten (5):** kun for indloggede medlemmer (redaktionen er også medlemmer), fordi den viser levende.
>    Indtil det er bygget, står den ikke som klar i den offentlige menu.
> 7. **»Er vi i familie?« (7):** på mobil et hurtigt værktøj med egen fane (»Det er mig« sættes én gang). På web vises
>    slægtskabet som kontekst på personsiden (»din oldefars bror«), og værktøjet ligger i menuen. Resultatet kan deles
>    som link. Indgår en levende person, kræver det login; synligheden styres af punkt 8.
> 8. **Synlighed af levende personer (8):** to lag. *Grundniveau:* det, der står i den trykte Aarbog (navn,
>    fødselsår, plads i slægten), vises for indloggede medlemmer; alle kan bede om at blive skjult. *Ekstra deling:*
>    hvert medlem vælger i sin profil, hvem der kan se mere (billede, »det er mig«, at kunne findes i »Er vi i
>    familie?«): kun redaktionen, egen slægt eller alle medlemmer. Standardvalget er det mest lukkede; børn får
>    strammere standarder; samtykke og tilbagetrækning gemmes med dato. **Grundlaget for grundniveauet afklares med
>    foreningens databeskyttelsesrådgiver, før det bygges.**
>
> **Følger af punkt 8 — forslag til ny ordlyd af invariant 8 i CLAUDE.md** (ikke indført; afventer punkt 8's afklaring):
> »**GDPR indbygget.** `person.levende` styrer synlighed: afdøde er offentlige; levende ses kun af indloggede medlemmer
> og kun på grundniveau (den trykte Aarbogs oplysninger), med ret til at blive skjult. Mere kræver medlemmets eget
> synlighedsvalg i profilen (standard: mest lukket; børn strammere). Kortlagt på RLS.«
>
> **Næste skridt:** designsystem (ét fælles sæt tokens for web og mobil), derefter navigation og varianter af
> hovedside, slægtsforside og personside i alle tilstande (mobilbredde, tom, indlogget), derefter overdragelse i
> `docs/design/`.

## BESLUTTET: 2018-20's fødsler og dødsfald bindes efter normaliseringsregel `dato-markoer-v2`; udføres før 6e-2 (2026-11-12)

> Projektejeren 2026-11-12, efter kommentaren på Conrad (392): hans fødsel og død står uden postens koordinat. Årsag:
> modellen skrev datomarkøren med (`* 21. april 1644`), og 6c-2's normalisering (`dato-markoer-v1`, `f.`/`†`, målt på
> 1939) blev aldrig kørt på 2018-20. Lukker decisions 2026-09-27 pkt. 3's åbne normaliseringsregel for datomarkører.
>
> - **Vej 1:** nye forslagsversioner med markøren fjernet (`red_normaliser_forslag`), derefter maskinel accept med
>   stikprøve på 20 og binding med de eksisterende writere. `binding_value_matches` ændres ikke.
> - **Variant (a):** én lille DDL (regel v2: `*` tilføjes for `person.birth`; markøren følger prædikatet) og én
>   datagang for fødsler og dødsfald sammen (≈ 509 bindinger: 267 + 242).
> - Kortark over resten (målt: 0 `REAL_DIFF`, 59 dato-`SKRIVEMAADE`, 15 `NO_FACT`) er en valgfri del 2 med eget GO.
> - **Rækkefølge:** indskydes før 6e-2 (lille, uafhængig af 6e-2's skrivninger). Roadmappet ændres ikke: leverancen
>   tjener trin 6's færdigbevis (b) for 2018-20.
> - Spec: `docs/superpowers/specs/2026-11-12-2018-20-dato-bindinger-design.md`.

## BESLUTTET: læserens fakta viser kun kildeteksten — mærkerne »bundet til bogens post« og »fra den oprindelige import« fjernes; justerer B11-spec'ens §4.4 (2026-11-12)

> Projektejeren efter 6e-1 i prod (Conrad, 392): mærkerne er underlige og unødvendige formuleringer. De beskrev vores
> arbejdsgang (trin 4-binding kontra citation fra importen), ikke bogen, og læseren skal ikke se redaktionens
> maskinrum (jf. afgørelse 9 i 6e). Kildeteksten skelner stadig: bundet kilde bærer postens koordinat
> (»DAA 2018-20, s. 201-202 · V-1«), importens kun bogen og evt. side (»DAA 2018-20«, »DAA 1939, s. 541«).
> »Kilde ikke registreret« bliver stående (spec 6e §9 pkt. 4 er stadig åben). Datamodel og RPC uændret; `kind`
> bevares i `PersonFactSource`, så færdigbeviser fortsat kan tælle andelen bundne.

## BESLUTTET: 6e's læserflade — valgt udgave forrest, den anden som note (visning C); justerer trin 6-spec'ens §3 pkt. 5 og §8 (b) (2026-11-12)

> Delspec 6e (`docs/superpowers/specs/2026-11-12-trin6e-laeserflade-design.md`) godkendt af projektejeren efter
> brainstorm med skitser, byggertjek og to Codex-runder (projektejerens ja til flere runder i sessionen).
>
> - **Visning C:** udgavevælgeren styrer biografi, fakta og linjer; hver oplysning står én gang i den valgte udgaves ord
>   og kilde; den anden udgave nævnes som »✓ også i DAA 1939«, »DAA 1939 skriver: …« eller »Kun i DAA 1939: …«.
>   **Justerer trin 6-spec'ens §3 pkt. 5** (der lod 2018-20-visningen vise kun 2018-20's fakta = skitse A): A skjuler
>   enighed og uenighed mellem udgaverne, og målarkitekturen kræver, at projektionen ikke skjuler uenighed.
> - **Justerer trin 6-spec'ens §8 (b):** 1939's kildeetiket er »linje, slægtled, nr.« fra placement, ikke »s. N · nr. x«
>   (1939's numre er gruppelokale). Etiketten skrives som **ny publiceringshændelse** i en ceremoni (afgørelse 7: »så
>   ligger det fast«), også for de 35 uplacerede med tom postdel via en lille schema-ændring (afgørelse 10).
> - **Bøgernes ord og redaktionens valg adskilles** (afgørelse 9): fakta-blokken viser hver udgaves egne ord; navnet
>   øverst er redaktionens valg, uden markering. Normalt følger det nyeste udgave.
> - **Ziesendorf:** linjeskemaets OCR-etiket for 1939's III rettes i 6e-2's ceremoni (afgørelse 8).
> - **Opdeling:** 6e-1 er klient-only (web); 6e-2 er DDL + ceremoni + web. Mobilen er backlog.

## NOTERET: åben backlog fra 6e's brainstorm og review (2026-11-12)

> 1. **Godsnormalisering:** godsnavne varierer mellem udgaverne og har OCR-fejl (»Kain« skal være »Kalø«). 6e viser
>    hver udgaves godser for sig.
> 2. **Mulige fejlkoblinger** fundet under målingen: komponent 527 (to fødselsår, 1743/1745) og komponent 66 (personerne
>    1257 og 1410). Skal vurderes af projektejeren; 6e ændrer ingen koblinger.
> 3. **Mobilen** deler ikke `buildPersonFacts` og får ikke 6e's læserflade; paritet når mobilen går i prod.
> 4. **Kildekobling i Redaktion** (godkendt): redaktørens fire faktawritere (`red_tilfoej_oplysning`, `red_opret_fakta`,
>    `red_edit_oplysning`, `red_upsert_fakta`) gemmer altid `source_id = NULL` og kilden som fritekst. Redaktøren skal
>    vælge kilden fra listen. Målt: 17 offentlige påstande; 13 fritekster navngiver en udgave, 6 med side, så de gamle
>    kan kobles mekanisk. Hører til søge- og koblingsværktøjet efter trin 6.
> 5. **OCR-rettelser gemt som påstande:** projektejerens navnerettelser fra juli 2026 på 1939-personer (1073, 1117,
>    1123, 1353, 1770) er OCR-rettelser, ikke nye påstande; de blev skrevet før `red_ret_ocr_felt`. Vurderes sammen
>    med punkt 4.
> 6. **Redaktionelt visningsnavn:** redaktionens navnevalg bør være en beslutning på identiteten (komponenten) med
>    begrundelse og historik, adskilt fra påstandene. I dag må det låne en kilde og sidde på én personrække (Conrad 392:
>    »Conrad« med fritekst »DAA 1939«). Evt. adelspatentets »Conrad Comte de Reventlow« som navneform (ny faktatype).
> 7. **Testrest:** et ikke-valgt overhoved-udsagn på person 476 har kildeteksten »Redaktionelt udpeget (præsensliste
>    v1-test)«. Tjekkes mod prod og fjernes, hvis det er en testrest.
> 9. **Relative datoer uden for personens fakta** (projektejeren 2026-11-12: »fx borgerlig og kirkelig vielse eller
>    andre lignende tilfælde der hænger sammen«): 6e-1 opløser dåb←fødsel og begravelse←død (spec §5.4a). Ikke opløst:
>    vielse (familiefaktum, 8 relative af 478; borgerlig/kirkelig vielse hænger sammen), embedernes periode (46 relative
>    af 1.256, fx »s.å.« om det foregående embede). Kræver bogens rækkefølge eller en eksplicit reference pr. påstand.
> 8. **Redaktørens visning af kildeløse fakta i læseren** (spec'ens §9 pkt. 4): ikke afgjort; »Tilføjet af
>    redaktionen« gør redaktionen for synlig. Alternativer måles senere.

## BESLUTTET: 6d-3's afgrænsning — 5b-vejen på 1939 med profil som data, dobbelt ægtefælle, læserrettelse og 1791 skjult (2026-11-10)

> Delspec 6d-3 (`docs/superpowers/specs/2026-11-10-trin6d3-relationer-design.md`) godkendt af projektejeren efter
> byggertjek og tre Codex-runder (budgettet overskredet med to runder; projektejeren frigav det for dagen).
>
> - **Spor R:** 1939's ægteskaber og forældre går gennem 5b's eksisterende RPC'er og writere. Writerens profiler
>   (i dag literalerne `relation-persona-2018-20-v1..v3`) bliver data; 1939 får én profil med foldning af linjeskift,
>   orddelinger og sidemarkører, også i beregningen af ægteskabsnummeret. Ægtefællens identitet er 1939's
>   legacy-række (trin 6-specen §6 pkt. 8). Maskinel accept følger 5b's hele eligibility-kontrakt.
> - **Spor D (projektejerens valg):** ≤44 kort, hvor en sammenfoldet person viser samme ægtefælle to gange;
>   »samme« skrives med `red_samme_som`, »ingen af dem« skrives ikke i basen.
> - **Spor L (projektejerens valg):** læserens familiekilde slår modparten op kanonisk for ægteskab, forælder og
>   børn; deployes før dataceremonien.
> - **Spor O (projektejerens valg, ændret efter Codex runde 2):** 1791 skjules med `red_set_privat`, ikke
>   `samme_som` til Conrad, fordi 1791's uforanderlige `navn`- og `død`-fakta så ville stå i Conrads faktaliste.
>   742/743's vielser findes med samme datoer på 540/541.
> - **Ændrer 6d-spec §7:** ingen `relation-child-v2`; 1939's 4 børneforslag står `proposed`, fordi børnebindingen
>   kræver `relation-child-v1`, som læser 1939's syntetiske koordinater. Ingen `person_create`: 1939's 7 ægteskaber
>   uden familie/ordinal og 2018-20's I-11 og II-35 står `proposed`. De 6 ægteskaber med to klausuler står `proposed`
>   (læserens gate kræver én). Forslag, der ikke bindes, tælles pr. årsag i runneren og `status.md`; ingen ny
>   dispositionsskrivning.
> - **Lukket fra 6d-2b's arv:** de 29 records uden narrativbinding har 0 relationsforslag; 933/935/940/1135 har ingen
>   familier eller `samme_som` og berører ikke relationerne.
> - **Fortrydelse:** ét regime — restore af dump taget før spor D, fra ethvert præfiks af ceremonien; efter
>   `VERIFY_OK` almindelig redigering, ingen selektiv ceremoni-fortrydelse.
> - **Ændret i plan-Task 0 (projektejerens valg 2026-11-10): kilde 1 udgår af 6d-3.** v3-reglen giver I-103 `I`
>   (`intet_navn`) og V-159 `U` (`flere_klausuler`); arket tillader kun `I`/`U`, så ingen persona kan oprettes, og
>   V-159 ville fejle læsergatens `n_support=1`. Alle 4 partsløse 2018-20-ægteskaber står `proposed` med årsag;
>   kilde 1 er byte-ens før og efter (spec §5.1.6). D-kandidaterne er målt til 42 hos 41 personer (specens 44 var en
>   øvre grænse).
>
> **I prod 2026-11-11** (`database-current-state.md` §27): 69 bindinger for kilde 3 (68 ægteskaber + 1 forælder),
> 42 `samme_som` (dobbelt 42 → 0), 1791 og 1795 private; kilde 1 uændret; browsertjek som anon OK.

## NOTERET: Redaktion mangler et entydigt søge- og koblingsværktøj til `samme_som` — åben backlog (2026-11-12)

> Fundet, da projektejeren skulle lave de 6 koblinger fra de omvendte D-kort i Redaktion (decisions 2026-11-11):
>
> - **Søgningen kan ikke finde personen entydigt.** Vælgeren under »+ Marker som samme person« filtrerer på
>   personens korte visningsnavn og viser højst 40 træf (`web/src/Redaktion.tsx:2012-2013`). 1939's »Anna« (1036) og
>   2018-20's »Anna Reventlow« (112) kan ingen af vejene findes, fordi begge vises som »Anna«. Der kan ikke søges på
>   person-id, årstal, slægtsled eller udgave.
> - **Advarslen i bekræftelsesdialogen er falsk for 1939-par.** Dialogen kalder `previewSammeSom(rawDb, [], …)`
>   (`web/src/Redaktion.tsx:2256`) uden de eksisterende `samme_som`-kanter, så forældre, der allerede er koblet på tværs
>   af udgaverne, ses som »konkurrerende forældre«. Med alle kanter folder alle 6 par (målt med core på stand-in
>   `…_slut`). »Sammenlign udgaver« sender kanterne med (`SammenlignUdgaver.tsx:259`).
>
> **Projektejerens ønske:** et søge- og koblingsværktøj, hvor to personer kan matches entydigt (fx id, fulde navn,
> leveår, forældre/ægtefælle, udgave, og direkte fra et kort). De 6 koblinger blev i stedet lavet af en privat runner
> (`~/.private/5ab-overfoersel/37-omvendt-samme-som.sh`) med samme RPC (`red_samme_som`). Dialogrettelsen er lille
> (send kanterne med); søgeværktøjet kræver en spec.
>
> **Status 2026-11-30:** dialogen er rettet (#317, 2026-11-12: den henter alle eksisterende kanter med
> `fetchSammeSomPar`). Søgningen er stadig åben: vælgeren filtrerer fortsat kun på visningsnavn og viser højst 40 træf
> (nu `web/src/Redaktion.tsx:2204`; linjehenvisningerne ovenfor er fra 2026-11-12). Noten kom først i main ved denne
> dato (stod på en ikke-merget gren).

## NOTERET: 1939-hovedperson ukoblet mens ægtefællen er koblet — det omvendte af 6d-3's D-tilfælde, åben backlog (2026-11-11)

> Fundet ved 6d-3's browsertjek: 612 (Mette von Rantzau) viser to ægtemænd, 2018-20's 75 (»Nicolaus von Reventlow«,
> familie 45) og 1939's 955 (»Claus [Reventlow] til Gaarz«, familie 392). Ægtefællens 1939-række 1474 → 612 var koblet
> før 6d-3; hovedpersonen 955 har ingen `samme_som` (Claus = kortform af Nicolaus). D-kortene dækkede kun »hovedperson
> koblet, ægtefælle ikke«. 6d-3 ændrede ikke tilstanden, men gav ægteskabet sin 1939-kilde. Årsagen: D's `p39`
> (personer med egen 1939-post, `person_external_id`) rummer kun hovedpersoner; 1939's ægtefællerækker har ingen
> ekstern nøgle, så definitionen kunne kun se det ene tilfælde.
> **Målt 2026-11-11** (stand-in `…_slut` = prod efter 6d-3; D's tvillingregel med rollerne byttet): 9 familier, heraf
> 742/743 = 1791 (privat via O). **7 kandidater** (1939-familie: hovedperson → 2018-20-kandidat): 392: 955 → 75,
> 395: 960 → 210, 438: 1036 → 112, 515: 1156 → 282, 638: 1376 → 312, 740: 1787 → 236, 748: 1803 → 290.
> **Udført 2026-11-12 (kortrunde):** projektejeren besvarede 7 kort (lokal HTML, manifest `1e1775da…`, flettet svar
> `237ff7a2…`): 6 × S, V02 (960 → 210) = I. V03 (1036 → 112) har dødsår 1632 i 1939 mod † 1602 i 2018-20, men samme
> person (Gram og Nybøl, g. m. Detlev von Buchwald, Flensborg); begge påstande står. 955 → 75 blev lavet i Redaktion;
> de 5 andre af runneren `37-omvendt-samme-som.sh` (`red_samme_som`, én transaktion, relation 2809-2813, change_set
> 3675-3679), prøvet på `…_slut` (apply, gentaget apply afvist, fortryd, skip af eksisterende). `verify` OK i prod. Core
> på `…_slut`: de 6 ægtefæller går fra 2 til 1 ægtefælle, personer med 2+ ægtefæller 59 → 53, 0 nye karantæner. Hænger sammen med 1939-navnereglen (»til <gods>«)
> og de 60 personer, der efter 6d-3 stadig har to eller flere ægtefæller (98 → 60).

## BESLUTTET: 6d-2b indsnævres til at trække forkert tilskrevne 1939-tekster tilbage; resten bliver kendte begrænsninger (2026-11-10)

> Målt 2026-11-10 på stand-in `daa5ab_ddl_standin_20261110150105_6d2afb` (= prod efter 6d-2a). 6d-2a §9 beskrev
> 6d-2b som tre nye mekanismer: binding af de viste tekster, 1939-profil til kildetekst-revision og grænsemekanisme.
> Målingen viser, at de næsten intet ændrer for læseren:
>
> - **Binding af de viste tekster:** 13 af 1939's 576 narrativer er ubundne (8 `grandfathered_publication`, 5
>   staged uden publicering). 5 er oversigtsomtaler (974, 977, 1013, 1014, 1802), som ikke må bindes (6d-2a §9). Ingen
>   af de 8 andre har en ledig post. Deres tekst står helt eller delvist i en post, der allerede er bundet til en anden
>   person (andel af narrativets tegn i posten: 1791 → 1198's post 94 %; 934, 933 og 935 → 931's 100 %; 929 → 930's 69 %;
>   1135 → 1130's 100 %; 940 → 1810's 56 %; 1795 bedst 64 %). 149b's migration passer heller ikke: den opretter en ny
>   persona fra `person_external_id.record_key`, og 1939's eksterne nøgler er gamle uuid'er, ikke `record-…`-nøgler.
> - **De 38 tekstrettelser** (6m, `kun_rapport`): 14 af de 15 poster har hverken narrativ, persona eller placement, og
>   10 ligger i oversigtszonerne. 8 er normaliseringer (4 sidemarkører, 4 orddelinger), ikke fejl i bogen; 7 ligger på
>   poster uden helpost (p83, p235, p278). 23 ændrer længden, og under 1939's `raw`-tekstform giver det enten
>   `CLAUSE_EVIDENCE_RENDITION_SPAN_INVALID` eller lydløst forskudte klausul-offsets (`schema.sql:4570-4577`).
> - **De 6 grænsefejl:** der findes ingen writer, der flytter tekst mellem records (afvist anker, anker v2,
>   `source_record_revision_event`), heller ikke for 2018-20. En sådan writer ville gøre 4 publicerede narrativer
>   forældede (601, 607, 704, 977) og tabe 7 bindinger. 6c-3's afstemningswriter har desuden en kendt fejl, der skal
>   rettes før en ny kalder (6c-3-spec, Codex-fund 2).
>
> **Projektejerens valg 2026-11-10:** 6d-2b bliver smal, og derefter følger 6d-3. Projektejeren godkendte alle fire
> kort (»fundene er korrekte, teksterne skal trækkes tilbage«). **I prod 2026-11-10** (`database-current-state.md` §26):
> fire tilbagetrukket, synlige 1939-narrativer 569 → 565.
>
> - **Indhold:** de forkert tilskrevne 1939-tekster, som læseren ser i dag, trækkes tilbage med den eksisterende
>   redaktørhandling (`red_tilbagetraek_legacy_narrative`, redaktionens narrativredigering). Kandidaterne er 1791
>   (navnet er et tekststykke fra Conrads post), 934 (en omtale i Hartvigs post), 929 (for det meste Dosos post) og
>   1795 (22 tegn, intet navn). Projektejeren afgør hvert tilfælde på et lokalt kortark med bogposten ved siden af. En
>   tilbagetrækning skjuler teksten uden at slette den og kan fortrydes (`red_fortryd_person_narrative_publication_event`
>   dækker `legacy_withdrawn`). 929 og 934 beholder deres tekst fra 2018-20 gennem `samme_som`. Ingen DDL, ingen ceremoni.
> - **Roadmap:** trin 6, led publicering, midlertidig legacy-afvikling. Værdi: læseren ser ikke længere en anden
>   persons tekst under et forkert navn. Erstatter 6d-2a §9's tre mekanismer. Review-budget: ingen kodeændring, intet
>   review.
> - **Færdigbevis:** hver tilbagetrukket henvisning har status `withdrawn` i prod med et `legacy_withdrawn`-event.
>   Biografilæseren leverer ikke længere teksten til anon. De øvrige 1939-narrativer er uændrede.
> - **Kendte begrænsninger (ikke i trin 6):** de 38 tekstrettelser, de 6 grænsefejl og rettelsen af afstemningswriteren.
>   Trin 6's færdigbevis (a) kræver de samme operationer som 2018-20, og grænsemekanismen findes heller ikke dér. Vision'en
>   gør det ikke til et mål at gøre 1939 internt perfekt. Rettelsen på narrativ 632 (person 963, staged) trækkes kun ud
>   af rapporten. *Billigere delvej (Codex-review 2026-11-10, fund 1):* de 13 rettelser af samme længde på 6 poster
>   med helpost (p9, p10, p11, p50, p68, p82) har ikke offset-problemet. Den eksisterende writer accepterer `raw`
>   (`schema.sql:3735`, `:4906`); kun Python-værktøjet mangler en raw-profil og et rettelsesmanifest
>   (`reimport_profile.py:299` kræver i dag foldet projektion), og 6m's offsets skal genfindes i helpostens tekst.
>   Ingen af posterne har læsertekst, så delvejen står i backloggen og ikke i trin 6.
> - **Flyttes til 6d-3's måling:** de 29 records uden narrativbinding (sider 498-539; 21 uden persona, 8 uden helpost),
>   som 6d-1-spec'en §7 lagde i 6d-2 og 6d-2a ikke nævnte. 6d-3 afgør, om relationerne kræver personas for dem.
>   Desuden de skjulte dubletter 1135 (af 1130) og 940 (af 1810) samt de skjulte 933 og 935 (staged, uden
>   publicering), hvis tekst er den samme omtale i Hartvigs (931) post som 934's (Codex-review fund 2).
> - **6d-3 skal rydde op i levnspersonerne** (ikke kun måle): en tilbagetrækning skjuler kun teksten, ikke personen.
>   1791 er offentlig og står som `partner` i familie 742 (med 1823) og 743 (med 1824). Formodentlig er det Conrads
>   (1198) to ægteskaber, så læseren ser »fyenske Rytterreg.)« som ægtefælle. 6d-3 bygger 1939's ægteskaber om og skal
>   flytte eller fjerne de to partnerskaber og afgøre, hvad der bliver af personen og dens 2 fakta. Afgøres 1795 som
>   et levn, gælder det samme for den (offentlig, 1 faktum, ingen familier).
> - **Ændrer** 6d-2a §9 og decisions 2026-11-07 (færdigbeviset »de 13 har record-binding«): af de 13 bindes ingen. 5
>   er oversigtsomtaler under reglen, de synlige forkerte trækkes tilbage efter kortene, og de skjulte står som ovenfor.

## BESLUTTET: 6d-2a's brud på tidsbudgettet accepteres; biografilæserens fart udskydes til før projektets afslutning (2026-11-10)

> **Målt i prod** (runner 34, `anon`, median af 3, samme base): `bio_alle` 12.679 ms i fase `foer` → 25.123 og
> 24.858 ms efter DDL'en (to kørsler) → 25.941 ms efter data (`verify`). Øvrige kald inden for budgettet (`facts_289`
> og `facts_529` lå over i første/anden DDL-kørsel, men DDL'en rører ikke faktalæserne, FAKTA er uændret, og begge
> var inden for ved `verify`: støj). Spec rev. 4 §4.1's grænse er max(basis × 1,10; basis + 20 ms) →
> `T6D2A_ANON_BUDGET_BRUDT`, runbookens stoppunkt før data.
>
> - **Hvorfor accepteret:** feedets kald med alle personer lå allerede over anon's 3 s før 6d-2a (fejlede i prod,
>   2026-11-09-noten). Personsidens kald (én persons foldede id'er, `web/src/data/public.ts`) er **målt i prod efter
>   data**: projektejeren, logget ud (anon), `/person/134` (1048's kort), browserens netværksfane: tre kald af
>   `public_person_bio_source_versions_v2` på 339, 209 og 487 ms, alle `200`; hele siden 5,62 s (alle sidens kald).
>   Den ekstra tid ligger altså i den del af `private.overview_mention_narratives`, der vokser med antal id'er.
>   Fortryd-DDL (restore under frys) blev vurderet ikke at ændre noget, brugerne mærker.
> - **Uforklaret:** samme DDL gav +2-8 % på stand-in'erne (6d2ab-6d2ae, efter `ANALYZE`), men +97 % i prod.
>   Generalprøven forudsagde det altså ikke. En rettelse skal først genskabe fordoblingen lokalt (fx stand-in uden
>   `ANALYZE`), ellers beviser en lokal måling intet.
> - **Projektejerens valg 2026-11-10:** 6d-2a's data går i prod trods bruddet (valg B frem for fortryd-DDL), og
>   optimeringen flyttes fra »næste opgave« (2026-11-09-noten) til **før projektets afslutning**.
> - **Kandidater, når den tages:** (1) oversigtsomtalerne (10 narrativer i alt) gemmes som afledt projektion, der
>   opdateres ved ændret `samme_som`/medlemskab, i stedet for at beregnes over hele `samme_som`-grafen i hvert kald
>   (ændrer rev. 4's »live uden gemt markering« — kræver ny beslutning); (2) feedet henter kun biografier for de
>   viste personer; (3) `EXPLAIN` i prod af planen for `bio_alle` (plan-forskel prod ↔ stand-in).
> - **Vagt indtil da:** basis for personsidens biografikald som anon er 209-487 ms (ovenfor). Hvert senere trins
>   `anon`-måling ser på personsidens kald; nærmer det sig anon's 3 s,
>   forsvinder biografien lydløst, og optimeringen rykker frem. Prod-runnere bør derfor måle et enkelt-persons
>   biografikald ud over `bio_alle`.

## BESLUTTET: 6d-3's kortomfang — kontrol, forælder og en diagnostisk stikprøve af de parkerede ægteskaber (2026-11-11)

> Målt på stand-in (prod-data + 6d-3's DDL + D/O): af 1939's 271 ægteskaber parkerer v3's navneregel 161 i udtrækket
> (`navn_uklart` 89, `partner_ligner` 52, `navn_afkortet` 8, `intet_vindue` 6, `flere_klausuler` 6); 110 bliver personas,
> 68 er maskinelt egnede, 22 af dem i den blinde kontrolstikprøve; 42 er ikke egnede (`name_or_rank` 22,
> `count_mismatch` 20). Specens overslag (≈220 maskinelle) holdt ikke. **Projektejerens valg:** kort for kontrollen (22)
> og forælderen (1) samt en lagdelt stikprøve på 20 parkerede ægteskaber; stikprøven er diagnostisk og binder intet i
> 6d-3. Fravalgt: det fulde kortsæt (≈226 kort, jf. memory »ingen flere fulde afgørelsesark«) og kun de nødvendige
> kort uden stikprøve. **Opfølgning (åben backlog):** en 1939-variant af navnereglen, målt på stikprøvens svar, så en
> større del af de 161 kan gå maskinelt.
> **Stikprøvens svar (2026-11-11):** 19 af 20 er rigtige match, som v3's navneregel parkerede på grund af 1939's
> navneform (»til <gods>« i legacy-navnet, titler foran og inde i navnet, rester af sidemarkør/orddeling inde i linjen,
> navnepartikler, omlyd); 1 påstand er selv forkert. Grundlag for opfølgningen; detaljer i planens Task 6.

## NOTERET: samme par i flere familier efter sammenfoldningen — stamtræet ikke tjekket, åben backlog (2026-11-11)

> Fundet under 6d-3's D-kort (spec §2.4): når både 1939-hovedpersonen og -ægtefællen er koblet med `samme_som` til
> et 2018-20-par, står parret som flere familier (fx 2018-20's familie + én fra hver af de to 1939-poster). Målt med
> core's `collapseSameAs`/`buildModel` på stand-in'ens data (= prod): **225 par med mere end én familie** (3 med tre).
> Tilstanden stammer fra 1939-importen; 6d-3 ændrer ikke tallet. Personpanelet viser hver ægtefælle og hvert barn én
> gang. **Ikke tjekket:** stamtræ og kolonner, der traverserer unionerne (`childrenByUnion`), kan vise parret to gange
> med børnene delt mellem familierne. **Projektejerens valg:** uden for 6d-3. Næste skridt: browsertjek af et par i
> stamtræ/kolonner; viser det dubletter, er rettelsen sandsynligvis i projektionen (forene unioner med samme kanoniske
> par), ikke i data.

## NOTERET: den fælles 5ab-runner sender ikke `profile_file` — åben backlog (2026-11-11)

> Fundet i Codex' review af 6d-3 (fund 4). Efter 6d-3 kræver `relation_persona_apply.sql`, `relation_batch_apply.sql`
> og `transfer_5ab_step_disposition.sql`/`_profile.sql` en `-v profile_file=<profil>` (relationsprofiler som data).
> Repo'ets kald og tests sender den; det gør den private fælles runner (`lib.zsh`'s persona- og ark-stier) ikke. 6d-3's
> egen runner bruger ikke de stier. **Konsekvens:** en senere ceremoni gennem den fælles runner stopper med
> `RELATION_PROFILE_FILE_REQUIRED` før skrivning (fail-closed). **Projektejerens valg:** udskudt; rettes, når den
> fælles runner bruges næste gang (profilfilen bindes da også i GO og replay). Begrundelsen er, at intet skrives
> forkert; at det også sparer en ny generalprøve af `lib.zsh` nu, er nævnt åbent.

## NOTERET: biografilæseren med alle personer og den direkte narrativlæsning ligger allerede om 3 s — åben backlog (2026-11-09)

> Målt i 6d-2a's Task 0 som anon på stand-in `…_6d1c` (prod + 6d-1, efter `ANALYZE`; median af 3):
> `public_person_bio_source_versions_v2` med alle personer (feedets form, `web/src/data/feedAux.ts`) ≈ 3080 ms;
> `select` på `public.narrative`, 1000 rækker pr. side ≈ 3000-3100 ms (RLS kalder publiceringsvagten pr. række).
> Anon-grænsen i prod er 3 s, og 6d-1 målte prod 2,5-2,7 gange langsommere end stand-in'en for koordinat-RPC'en —
> feedets biografikald fejler derfor sandsynligvis allerede i prod. Ikke målt i prod endnu (kun i projektejerens
> shell). **Projektejerens valg:** uden for 6d-2a; 6d-2a's budget er relativt (højst +10 %, spec rev. 4 §4.1).
> Næste skridt: én læsemåling i prod; derefter en løsning (fx feedet sender kun de viste personer, eller vagtens
> tilstandssammenligning gøres billigere), så den er klar før 6e.
>
> **Målt i prod 2026-11-10** (projektejerens shell, før 6d-2a): `bio_alle` 13.053 ms (≈4,5 × stand-in'en; koordinater
> 1.414 ms). Feedets biografikald fejler altså i prod i dag. **Projektejerens valg 2026-11-10:** 6d-2a går i prod
> først; biografilæserens hastighed er næste opgave bagefter. *Ændret samme dag: udskudt til før projektets
> afslutning (beslutningen ovenfor).*

## NOTERET: 6d-2a's kendte begrænsning — appens karantæne kan skjule både oversigt og detaljepost (2026-11-10)

> Codex-review af grenen (fund B1, = spec rev. 4 fund 8): reglen tæller kun offentlige personer på stien, men appens
> `collapseSameAs` kan sætte en komponent i karantæne af andre grunde. Gør den det for en komponent med en
> oversigtsomtale, mister oversigtspersonen sin biografi i læseren uden at få detaljepersonens i stedet. Målt på en
> prod-kopi med 6d-2a: ingen af de 11 komponenter er i karantæne (9 karantænegrupper før = efter). Færdigbeviset i prod
> gentager karantænetjekket; en fremtidig ændring af karantænereglerne skal tage hensyn til reglen.

## BESLUTTET: 6d-2 deles i 6d-2a og 6d-2b; oversigtsomtaler vises ikke som biografi (2026-11-09)

> Delspec `docs/superpowers/specs/2026-11-09-trin6d2a-oversigtsregel-identitet-design.md` (godkendt, rev. 3; rev. 4
> efter Codex-runden: reglen beregnes live i biografilæseren uden gemt markering, narrativ-RLS uændret, relativt
> tidsbudget — projektejerens valg 2026-11-09).
>
> - **Opdeling:** 6d-2a = oversigtsreglen, retningen i `samme_som`, 1014's kobling og tre oversigtspersonas'
>   identitet. 6d-2b = binding af de viste tekster (149b's migration kræver `record_key`, som kun 8 af 1939's 576
>   legacy-rækker har), 1939-profil til kildetekst-revision (38 rettelser), grænsemekanisme (6 grænsefejl). Grund:
>   to bygherre-tjek viste, at 2b kræver ny DDL i tre skriveveje.
> - **Oversigtsreglen (projektejeren):** en 1939-tekst vises ikke som biografi, når personen selv er uden gældende
>   1939-medlemskab, og komponenten har en anden, offentlig person med et og en synlig tekst. Maskinel, afledt,
>   automatisk og reversibel; skjult er ikke slettet; fakta og hændelser beholder kildelinjen. Er oversigtens tekst
>   den eneste om personen (Henning 1849), vises den.
> - **Retning:** redaktøren vælger *om*, systemet vælger *retningen*, når data kan afgøre den.
> - **Ændrer decisions 2026-11-07:** færdigbeviset »de 13 har record-binding« erstattes af 6d-2a §8 og 6d-2b.
> - **Ændrer decisions 2026-11-09 B:** dubletternes læservirkning løses af reglen (de fire par er allerede koblet via
>   deres 2018-20-person); den redaktionelle sammenlægning (identitet peget om, person udgår) bliver backlog.

## NOTERET: 6d-1 i prod — ledger via identitet, afledt B6 og afgørelse 4 som bygget (2026-11-09)

> Kørt i prod 2026-11-09 (GO `c8f09536` og `79609895`; færdigbevis `evidensbaseret-genimport/placement-6d1-prod.md`).
> Tre valg fra spec'en (§5.3, §5.4, afgørelse 4) står nu som bygget:
>
> 1. **Ledgeren kobler via identitet.** `record_legacy_disposition` godtager `mapped`, når legacy-rækkens person er det
>    accepterede kanoniske mål for en persona med accepteret persona-placement på placementens record — ikke via
>    postnøgle. 528 `mapped`. En uændret disposition får ingen ny version, så de 48 `retained_legacy` beholder 5c-1's
>    version 1; planens grund er kontrolleret i transaktionen, men ikke gemt. Skal grunden kunne læses senere, skal en
>    ny version skrives bevidst (ikke 6d-1).
> 2. **B6 er en læse-kun funktion.** `private.membership_component_states()` afleder `corroborated`/`conflict`/
>    `single`/`none` pr. `samme_som`-komponent (kun `afklaret`). Efter 6d-1: 441 / 3 / 212 / 224. Trin 6's færdigbevis
>    (c) er dermed opfyldt i data; læservisningen er 6e.
> 3. **Afgørelse 4 (læseren uændret for 1939):** `public_person_source_coordinates` bruger kun placement for en kilde,
>    når dens placements er entydige på `(entry, printed_number)`. 1939's numre er gruppelokale, så læserens
>    1939-rækker er byte-ens (`KOORD_SRC` uændret); prisen er ≈1,25 s for RPC'en som anon (før ≈0,55 s), accepteret
>    til 6e (decisions 2026-11-09 pkt. 4).

## BESLUTTET: 6d-1's generalprøve — helpost-regel, henvisningspost uden placement, staged biografier og læsertid (2026-11-09)

> Generalprøven på en stand-in fra prod-dumpet `1653c8f7…` (9/11) fandt tre fejl i ceremonien og to forhold, som
> projektejeren afgjorde.
>
> 1. **Helposten følger skemaets regel** (`be4001dc`). 1939's records har accepterede under-forekomster (fakta,
>    ægteskaber, relationer) med egne rod-observationer, så »den eneste rod-observation« fandtes ikke for 228 records.
>    Ceremonien bruger nu `private.record_helpost_status` med profilens helpost-type (`helpost_kind=person`).
> 2. **En henvisningspost placeres ikke** (`cf3ef35a`, projektejerens valg). Kortrunden modelgodkendte en
>    `cross_reference`-post (PDF 539, nr. 2 i gruppe III), som ingen personpost har. `approvals_1939` springer
>    `cross_reference` og `structural_context` over; kortene er uændrede. 528 records placeres i stedet for 529.
>    Henvisningerne tages op med dubletpersonerne i 6d-2/6d-3.
> 3. **Staged biografier uden for placeringen stopper ikke ceremonien** (`c32b414d`). Personerne 963 og 967 (staged
>    siden C0) har publicerede biografier, hvis baseline ved kontrakt-cutover fangede den blokerede tilstand; deres
>    records ligger i oversigtszonen. Kravet om tilladt publicering gælder kun records, der placeres.
> 4. **Læsertiden accepteres i 6d-1; 6e gør koordinat-RPC'en billigere** (projektejerens valg).
>    `public_person_source_coordinates` kalder `membership_is_current` pr. medlemskab (≈0,5 ms), og 6d-1 tilføjer 528:
>    som anon 225 → 580 ms på stand-in, i prod målt 563-612 ms før (faktor 2,5-2,7), forventet ≈1,45-1,57 s efter,
>    to kald pr. indlæsning (1113 rækker, sider à 1000), anon-grænse 3 s. 1939's rækker vises som legacy til 6e og
>    giver intet output for prisen. 6e, der alligevel omskriver RPC'en, skal gøre den billigere, før en ny udgave
>    lægges på; alternativet (kildegaten før aktualitetstjekket) ændrer læserens regel og blev fravalgt nu.
>
> **Åben backlog (konfliktkort, spec §6 pkt. 3):** komponenten 137↔937 (`samme_som` afklaret) bliver `conflict`:
> 2018-20 linje II nr. 1 (slægtled 1, linjens stamfader), 1939 Stamme-holstenske nr. 3 (slægtled 4), som mappingen
> fører til linje I. Sandsynligvis en linjegrundlægger, der står sidst i stammen og først i grenen. 6d-1 skriver
> intet om den; projektejeren afgør senere. De to andre konflikter fandtes før (178: 2018-20 III/IV, 1939 bekræfter
> IV; 255: kun 2018-20).

## BESLUTTET: 1939's nedstigningsoversigter er oversigtszoner uden placement; 4 dubletpersoner er åben backlog (2026-11-09)

> Opdaget af projektejeren: PDF 496-510 (trykt s. 7-21) forklarer sammenhængen mellem linjerne i kort form med
> henvisninger til detaljeposten (»Cay Friedrich … (se S. 75)«). Målt mod siderne rummer afsnittet tre slags tekst:
> **fællesstammen** (A holstenske, B ældre meklenborgske: ægte detaljeposter for middelalderens slægtled, kun her),
> **to nedstigningsoversigter** (PDF 504 »Fra ovennævnte Joachim …« til 505 »… ugift 1773.«; PDF 508 »En Sønnesøn (?)
> af Henning …« til 510 »… Mandsstammen i 1773.«, inkl. C's Gallentin-indledning) og intet andet. Oversigternes
> nummererede punkter (»1. Geheimeraad Ditlev«) havde narret alignmentet: guidens Stamme-ældre-meklenborgske.VI.1/VI.2
> blev parret med to oversigtspunkter (machine_ok), mens de ægte Henrik og Henning stod `ikke_alignet`.
>
> **A (gjort, 6d-1):** profilen `header-1939-v1.json` får `oversigtszoner` (to ankerpar, hvert entydigt i både Calamari
> og raw.txt, fail-closed `HEADER_OVERSIGTSZONE_ANKER`). Records, der begynder i en zone, får `unresolved` med
> `['uden_post', 'oversigtszone']` (ingen placement; ledger `ingen_nummereret_post`, ceremonien uændret) og indgår
> hverken i alignmentet eller hulparringen; guidens v2-oversigtsposter i zonen (Oversigt.Indledning.U1-U7) fjernes fra
> hullerne. En parret stamfader uden guidens slægtledsoverskrift (PDF 505: B's »I.« er »1.« i raw.txt og tabt i
> Calamari) får et gruppekort med v2-segmenteringens slægtled. En stammegruppe, der kun er en beskrivelse (PDF 503:
> »VII C. / Lyder Reventlows Søn:«), får gruppekort med beskrivelsens slug som værdi og besvares J/N af projektejeren.
> Manifestet efter: 27 records i zonerne (8 med persona), 414 machine_ok / 178 unresolved, 21 gruppekort, 20
> strukturkort, alle invarianter sande. Kortrunden bygges om (57 kort genbruger modelsvaret, 9 er nye).
>
> **Følge:** af de 8 personas i zonerne har 7 en detaljepost andetsteds. Den ottende, **1849 Henning (levede
> 1456-94)**, står kun i oversigten på PDF 508 og får ingen 1939-placement og intet 1939-medlemskab. Det er ikke nyt:
> før zonerne lå hans record som strukturkort (`ikke_parret`), forudfyldt N efter Gate A pkt. 3. Personen består med
> sine påstande; en placering som stammeperson kan tages op senere.
>
> **B (åben backlog — ikke 6d-1):** fire 1939-personer er oprettet alene fra en oversigtsomtale og dublerer personen
> fra detaljeposten (målt på stand-in c3h, prod-kopi 8/11): **991↔995** Iven †1569 (PDF 512), **992↔996** Sivert
> (PDF 513), **1017↔1071** Detlev †1783 (PDF 520), **978↔1136** Frederik til Neudorf / Friedrich †1728 (PDF 532).
> Oprydning via evidenskæden: oversigtspersonaens identitet peges om til detaljepostens person, og den overflødige
> person udgår (redaktionel sammenlægning; 1017 har historik i C0-efterkørslen). Desuden tre oversigtspersonas uden
> accepteret identitet (Ditlev †1664, Cay Friedrich †1762, Ditlev †1690) kan bindes til detaljepostens person. Ikke
> dublet: 1849 Henning (levede 1456-94) findes kun i oversigten; sønnen »se S. 39« er 960. Sidehenvisningerne i
> oversigterne er det stærkeste bevis ved parringen. evidenspas_v2 (7/2026) fangede 7 andre oversigtsdubletter.

## BESLUTTET: 6d-1's kort besvares af en model mod PDF-siden; projektejeren ser undtagelser og 5 stikprøver (2026-11-09)

> Ændrer kortrundens udførelse i beslutningen nedenfor (samme dag). Projektejeren: »bruge sonnet eller opus til disse,
> for at minimere mit arbejde med at genlæse ting« (præcedens: 6m's modelgennemgang og beslutningen 2026-11-05 om
> 1939-tekst til en model). Grundlaget før kortene, efter to rettelser i manifestet: (1) 1939's legacy-nøgler for gren
> VI er et løbenummer i bogens orden, ikke gruppens trykte nummer, så 26 falske `uenig:legacy_nr` forsvandt (391
> maskinelt godkendte, 201 uafklarede); (2) overskrifternes sider var Calamari-sider, mens databasens forekomster i
> samme rendition bruger PDF-sider — nu `CALAMARI_R6_TO_PDF_V1` i profilen, 592/592 sider = recordens `page_from`.
> Kortene (81): 20 blinde stikprøver; **18 gruppekort** for 98 poster (13 gruppe-romertal, 5 slægtled; ikke 19/121 —
> stamme-rettelserne flyttede tallene); 32 strukturkort; **nye:** 6 stammegruppe-kort (23 poster, beskrivelse i
> fællesstammen uden nyt romertal: slægtleddet bekræftes, ellers forbliver posterne uafklarede) og 5 nummerkort (nummeret
> springer i guiden). 45 poster får ingen placement (44 `uden_post`, 1 barn i forælderens slægtled).
>
> **Beslutning:**
> - **Opus læser PDF-siden** (sidebilleder af `Dansk Adels Aarbog - Reventlow 1939.pdf`, s. 496-598) og besvarer hvert
>   kort **blindt**: inputtet rummer ikke guidens værdi, maskinens slægtled/gruppe eller legacy-tal. Svaret rummer den
>   ordret læste linje og en sikkerhed. Inputtet bygges af et script i en jobmappe; modellen læser aldrig `~/.private`
>   eller `work*/`.
> - **Enighed** mellem modellens læsning og guiden/maskinen godkender kortet. **Uenighed eller ulæselig side** → en kort
>   undtagelsesliste til projektejeren (side, spørgsmål, modellens læsning, guidens værdi); hans svar afgør kortet.
>   Projektejeren slår desuden **5 tilfældige af stikprøvens enige poster** op. En afvigelse i stikprøven, som han
>   bekræfter, stopper og går tilbage til Task 1 (som før); modellens fejllæsning alene stopper ikke.
> - **Evidensen siger, hvem der læste:** placements fra model-godkendte kort får basis `model_page_review` med model og
>   briefens sha i `human_review`-feltet (`reviewer_kind`), projektejerens svar `human_group_review`. DB-feltnavnet
>   `human_header_levels` bevares (nærmeste-reglens undtagelse læser det); niveauet er bekræftet mod den trykte side,
>   uanset læser.
> - Kortfladen bliver undtagelseslisten (lokal HTML) i stedet for 6c-1-kortsiden med 81 kort.
>
> **Resultat (9/11, efter oversigtszonerne og rettelsen af slugte romertal; tallene ovenfor er forældede):** 66 kort
> (20 K, 21 GK, 20 SK, 5 NK; ingen SG). Opus enig på 54; projektejeren besvarede 12 undtagelser og 5 kontroller
> (alle J, ingen afvigelse). Approvals: 15 record-godkendelser + 21 gruppekort (35 model, 1 projektejer: Dr. Lyders
> beskrivelsesgruppe). **529 af 592 records placeres** (414 maskinelt, 115 via kort). Uden placement: 27 i
> oversigtszonerne, 26 `uden_post` (Gate A), 7 unummererede ægte stammeposter (PDF 499, 506 »III. Af den tredje
> Slægtsfølge …«, 541), 3 under en overskrift, Calamari har tabt (PDF 508, 532, 533).
>
> **Opfølgning (åben backlog):** de 7 unummererede stammeposter og de 3 under tabte overskrifter kan placeres i et
> senere skridt (strukturkortet kræver et trykt nummer; overskriften skal forankres). Projektejerens spørgsmål om
> fællesstammens model blev afklaret mod bogen: romertallet er slægtleddet (PDF 506 »den tredje Slægtsfølge«,
> henvisningerne »— Sønner: VI.«), mens linjerne trykker »Ottende Slægtled.« + gruppe-romertal (PDF 520).

## BESLUTTET: 6d-1's kortrunde — gruppekort for 19 manglende overskrifter og nærmeste-reglens undtagelse (2026-11-09)

> Plan `docs/superpowers/plans/2026-11-08-trin6d1-placement-medlemskab.md` (Task 3b, 1c, 7 r2, 8). 121 personposter står
> under 19 overskrifter (14 grupper, 5 slægtled), som raw.txt kender, men Calamari-renditionen ikke har. Projektejeren
> valgte **19 gruppekort**: han bekræfter mod PDF'en overskriftens værdi (romertal/ordinal), og bekræftelsen er
> evidensen for det niveau (basis `human_group_review`, som 5c-1's gruppegodkendelser; guidens linje-hash følger med).
> Det ændrer Gate A's regel »værdier kun fra Calamari« for netop disse poster: værdien kommer fra projektejerens
> læsning af siden. Konsekvens i DB: `private.placement_header_violations` springer nærmeste-tjekket over for præcis
> det bekræftede niveau, når placementens evidens har `human_header_levels` med niveauet og `header_ids` ikke angiver
> et id for det (linje kan aldrig undtages; lavere niveauer tjekkes stadig). Målt: uden undtagelsen ville databasens
> nærmeste-regel give 64 af de 121 poster den forrige gruppes eller det forrige slægtleds overskrift (55 slægtled, 9
> grupper). db-verify tæller placements med menneskelige niveauer. Fravalgt: at forankre en bekræftet overskrift i
> renditionen ved posthullet (fabrikeret evidens) og at angive den forrige overskrift (forkert evidens). Desuden: **32
> poster med ukendt struktur** (17 uparrede, 4 OCR-tabte numre, 11 uden nummer-match) kommer på kort med nærmeste
> Calamari-overskrifter og projektejerens nummer fra PDF'en.

## BESLUTTET: 6d-1's Gate A — 1939's overskrifter guides af raw.txt og forankres i Calamari-renditionen (2026-11-08)

> Plan `docs/superpowers/plans/2026-11-08-trin6d1-placement-medlemskab.md`, Task 0 (stand-in c3h). Calamari-
> renditionen, som 1939's records er forankret i, har mistet centreringen: segment.py's 1939-grammatik finder 5
> linjeoverskrifter (I mangler), 5 slægtled og 0 gruppe-romertal (raw.txt: 6, 48, 75; stammen 43 poster under 2
> sektioner). Overskrifternes tekst står der dog: søgt i vinduet mellem samme naboposter genfindes linje 6/6, stamme 2/2,
> slægtled 44/48, gruppebeskrivelser 68/77, romertal 29/75. Projektejeren sagde ja til alle seks anbefalinger:
> 1. **Kilde (6a):** raw.txt (sha `efab316b…`) er guide og kontrol; overskrifterne skrives som uankrede observationer på
>    Calamari-renditionen, hvor de genfindes. Ikke genfundne → kort. Validatoren ændres ikke. Samme princip som
>    build_1939_v2 (»struktur fra raw, prosa fra Calamari«). Fravalgt: raw.txt som ny rendition + validator på tværs af
>    renditioner (ændring af proveniensmodellen).
> 2. **Fællesstammen:** hver stammesektion bliver en entry i 1939's linjeskema; linjearket afgør dens linje.
> 3. **Records uden nummereret post — revideret samme dag** (godkendt på et forkert grundlag: 37 målt via Calamari-
>    segmenteringen). Målt mod raw.txt's 1939-v2-segmentering er de 83 records uden nummer i Calamari: 18 oversigtsposter,
>    18 stamfædre (17 i grenene, 1 i stammen; uden nummer i bogen selv), 4 med OCR-ødelagt nummer og 43 uparrede (17 med
>    persona). Et første genspørgsmål antog fejlagtigt, at stammens 38 var stamfædre (raw: 43 nummererede stammeposter);
>    projektejerens endelige svar på de rettede præmisser: **stamfædrene placeres uden nummer** (gren, slægtled og
>    gruppe fra overskrifterne; maskinelt kun med én stamfader i gruppen, ellers kort); **de 4 og de 17 uparrede med
>    persona går på kort** med raw.txt's forslag; **oversigtens 18 og de 26 uparrede uden persona** får ingen placement
>    (`retained_legacy` med grund).
> 4. **Læseren:** `public_person_source_coordinates` bruger kun placementkoordinater for en kilde, når dens gældende
>    placements er entydige på `(entry, printed_number)`; ellers legacy for hele kilden. 1939's numre er gruppelokale
>    (53 numre deles af 389 poster), så 1939 vises som i dag indtil 6e; 2018-20 byte-ens.
> 5. **Tre personas uden accepteret identitet:** record-placement, ingen persona-placement eller medlemskab. Antallet af
>    persona-placements beregnes af manifestet (højst 534: 29 personas sidder på records uden nummereret post; rettet
>    efter Codex r1 #1 — »560« var en regnefejl). De 29 får intet 1939-medlemskab i 6d-1.
> 6. Task 0 måles på c3h i stedet for en frisk prod-kopi (`dump-kopi` læser prod og er ikke på allowlisten; 6c-3 rørte
>    kun 2018-20). Frisk stand-in til generalprøven (Task 9).

## BESLUTTET: 6d deles i 6d-1, 6d-2 og 6d-3; medlemskab før relationer; 1939's »linje« er grenen (2026-11-08)

> Delspec 6d godkendt med specens §3 og §9: 6d-1 (overskrifter, placement, revalidering, ledger, medlemskab og afledt
> B6), 6d-2 (personas for de 21 records uden, de 13 narrativer, identitetsflytningerne, de 39 tekstrettelser), 6d-3
> (relationer; børn på placementkoordinater). Justerer trin 6-specens §5's interne rækkefølge: medlemskab/B6 rykker
> før relationerne, fordi færdigbevis (c) kun afhænger af placement og medlemskab. 1939's grene er entries i
> linjeskemaet; slægtled og gruppe står i `section_path`. Læserens visning af 1939-koordinaterne hører til 6e.

## BESLUTTET: B6 bygges som afledt bekræftelse på komponentniveau, ikke som flere grundlag pr. medlemskab (2026-11-08)

> Delspec 6d (`docs/superpowers/specs/2026-11-08-trin6d-placement-relationer-medlemskab-design.md` §5.4). Justerer
> trin 6-specens §6 pkt. 3 (»et medlemskab kan have flere kildegrundlag … datamodellen afgøres i 6d«).
>
> - **Grund (målt på stand-in fra prod, Fable-review):** 1939's personas peger på kilde 3-personrækker (trin 6-specen
>   §6 pkt. 8), mens de 458 medlemskaber, de kunne bekræfte, ligger på 2018-20-rækker i samme `samme_som`-komponent.
>   Et medlemskab har PK `(person_id, lineage_id)`, og fem funktioner plus læseren læser dets ene `source_basis`. Et
>   1939-grundlag på 2018-20-rækkens medlemskab ville kræve dem alle omskrevet og fortrydelse pr. grundlag.
> - **Afgørelse (projektejeren):** hver udgave giver sin egen personrække medlemskab som i 5c-1; `corroborated`,
>   `conflict` og `single` afledes af en læse-kun funktion over komponentens medlemskaber, kun gennem `samme_som` med
>   `afklaret` konklusion. Promotionen får en vagt, så et medlemskab aldrig overskrives af en anden kildes grundlag.
> - **Følge:** trin 6's færdigbevis (c) opfyldes, når mindst én komponent er `corroborated` (to kilder, samme linje);
>   læservisningen af det hører til 6e.

## NOTERET: review-budget for delspec 6d overskredet med én Fable-læsning af udkastet (2026-11-08)

> Projektejeren bad om et review af udkastet. Fable (stående ja, memory) gav NO-GO med 10 fund, alle indarbejdet
> (specens §11). Budgettet i spec-hovedet (1 Codex-runde på spec+plan, 1 på diffen) står uændret.

## BESLUTTET: 6c-3's modelsvar er sammensat pr. post af tre kørsler — godkendt af projektejeren, valg A (2026-11-08)

> Det forslagsmanifest, data-ceremonien binder (`manifest_content_sha256` 95928243…, runner-manifest 5cc7f719…), er
> ikke én modelkørsel. Det er sat sammen pr. post af tre kørsler med samme model (`gpt-5.6-terra`), prompt (1.0.0) og
> runner-manifest. Hvert valgt svar er et uredigeret modelsvar fra cachen, og alle har været gennem kortene
> (stikprøve 10 × B, 3 × D) og T/V-arket.
>
> - **Hvem afgjorde hvad:** projektejeren godkendte 8/11 en genkørsel af de 5 poster med tab, efter T/V-arket fra
>   kørsel 1 viste 6 tilbagetrækninger. *Reglen for at vælge mellem kørslerne* afgjorde hovedsessionen selv
>   (»Ruling« i SDD-ledgeren). Den er ikke forelagt projektejeren. Reglen er: pr. post vælges den kørsel, der
>   genfinder flest gamle bindinger, og derefter flest ubundne gamle nøgler.
> - **Valget** (`~/.private/6c3/model-final/sammensaetning.json`, cache-nøgle og fil-sha pr. post): kørsel 1 (alle
>   9 poster) for I-17, I-18, I-32, I-33 og III-37; kørsel 2 (5 poster) for I-44, I-89 og I-9; kørsel 3 (2 poster)
>   for I-11.
> - **Hvad det betyder i tal:** kørsel 1 alene giver 10 genbundne og 6 tilbagetrukne kildehenvisninger. Det sammensatte
>   svar giver 14 genbundne og 2 tilbagetrukne. De fire, der kommer tilbage, er I-11's børn, I-44's forældre og
>   navnene på I-89 og I-9. I-9's titel og III-37's børn tabes i alle tre kørsler.
> - **Indvendingen:** at vælge den kørsel, der stemmer bedst med den gamle import, belønner overensstemmelse med de
>   gamle data. Det svarer til at plukke de bedste resultater. Prod får et bedre tal, end én kørsel ville give.
>   Variationen mellem kørslerne viser samtidig, at modellens læsning af disse poster ikke er stabil.
> - **Argumentet for:** en binding genskabes kun, hvis den nye påstand matcher den gamle i SQL
>   (`binding_value_matches`) og bogen stadig siger det (stikprøven). Udvælgelsen kan altså ikke skabe en binding, der
>   ikke står i bogen. Den kan kun vælge mellem læsninger, hvor modellen fandt den.
> - **Valgmuligheder, der blev forelagt:** A) behold det sammensatte svar (klar, øvet på c3e/c3f/c3g). B) kørsel 1
>   alene (kræver svar på dens T/V-ark med 6 linjer, en ny pakke og en ny generalprøve). C) én frisk kørsel af alle 9
>   poster, brugt som den er (ca. 180.000 tokens og nye kort, T/V og generalprøve; viser samtidig stabiliteten).
> - **Afgørelse (projektejeren 8/11): A.** De fire ekstra bindinger er efterprøvet mod bogen. Navnene på I-89 og I-9
>   blev besvaret B på faktakortet. I-44's forældre og I-11's børn blev godkendt på forælder- og børnearket, som de var
>   forudfyldt. Projektejeren så derudover I-44's linje igen i kontekst-siden før afgørelsen. Ustabiliteten mellem
>   kørslerne er et fund til 6d, ikke en grund til at genkøre her.
> - **Fremover:** udvælgelsesreglen var valgt efter kørslerne. Bliver genkørsel pr. post normal praksis, skal reglen
>   være et værktøj med et fast kriterium, besluttet før kørslen (Task 8-note 7).

## BESLUTTET: 6c-3's afgrænsning — specens §8 pkt. 1-6, `BEGGE` flyttet til opret-benet/6e (2026-11-07)

> Delspec 6c-3 (`docs/superpowers/specs/2026-11-07-trin6c3-a6b-resten-design.md`) godkendt med anbefalingerne:
> genkørsel med den oprindelige model og prompt (pkt. 1); de 4 forælder/barn-afgørelser genbesvares på kort (2);
> `BEGGE` (fakta, der både er rettelse og ny oplysning) flyttes fra 6c-3 til opret-benet/6e (3); I-84 forbliver
> parkeret (4); DDL-blok 6c-3a med genbrug af ægtefælle-persona, så de 3 ægteskaber genbindes (5); afstemningen
> kvitteres i en ny generel tabel (`private.text_revision_reconciliation`) i samme blok (6).

## NOTERET: værktøjsrettelser fra 6c-3's kortrunde — åben backlog (2026-11-08)

> Fra Task 7's kort- og T/V-runder. Ingen af dem påvirker prod-ceremonien, som kun genbruger svarene. De gør næste
> kortrunde (6d) lettere:
>
> - forælderarket mangler kontekst: HTML-siden med post, side, barn og familiens forældre og børn (nr = `row_no`)
>   blev bygget privat og bør være et repo-værktøj;
> - T/V-siden skal vise den gamle påstand (familie med navne) og sige »bogen siger det stadig; modellen udtrak det
>   ikke«;
> - kortet viser bevidst ikke klassen, så mærket »B = bogen og databasen er enige« findes ikke. Vejledningen skal
>   stå på kortet;
> - genkørsel og sammensætning pr. post (cachekort + sammensæt) bør være et værktøj, hvis det bliver praksis (se
>   ovenfor);
> - `relation_persona_input.sql` skal køres med `psql -q`, ellers kommer `SET`/`COMMIT` ind i JSON'en;
>   `run_evidence_43b.py --out` er en fil, ikke en mappe.

## NOTERET: manuel indtastning af en påstand efter bogen, når modellen ikke udtrækker den — åben backlog (2026-11-08)

> Fundet i 6c-3's genkørsel (Task 7). Efter tekstrevisionen kan en binding kun genskabes, hvis modellens nye
> læsning af posten indeholder samme påstand. To påstande kom ikke med i nogen af tre kørsler, selvom bogen stadig
> siger dem: I-9's titel (påstand 379) og III-37's børn (familie 157). Projektejeren trak dem tilbage (T); faktum og
> familie står uændret, men uden kildelinje til 2018-20-posten.
>
> - **Behov:** en redaktør skriver påstanden ind efter bogen (prædikat, værdi, citeret klausul) som en
>   menneskelæsning, der derefter afgøres og bindes som en modelpåstand, med samme proveniens som 6m del 2's
>   `menneske-laesning-v1` (`red_ret_forslag`), som kun kan rette et eksisterende forslag.
> - **Første brug:** de to tilbagetrukne henvisninger fra 6c-3 kan genskabes.
> - **Retning (ikke besluttet):** ny skrivevej eller udvidelse af `red_ret_forslag`; placering i roadmapet afgøres af
>   projektejeren.

## BESLUTTET: 6c-3's genkørsel — de 10 % afviste claims accepteres, og det nye I-11-ægteskab udskydes (2026-11-08)

> Fra Task 7's øvelse på stand-in'en (`daa5ab_ddl_standin_20261107211140_c3b` + blok 6c-3a). Modellen
> (`gpt-5.6-terra`, prompt 1.0.0) dækkede 9/9 poster med 69 claims; runnerens kontraktværn afviste 7 (10,1 % mod
> 2018-20's 5,1 %). Det er to mønstre: 4 × `mention.organization` (ukendt prædikat) og 3 × `person.name` afleveret
> som objekt `{raw, normalized}` i stedet for tekst (I-17, I-89, I-9).
>
> - **Afviste claims (projektejerens valg 1):** accepteres. Af de 9 bundne fakta genfindes 6; de 3 andre (I-89 navn,
>   I-9 navn, I-9 titel) trækkes tilbage via T/V-arket. De to navne-tab skyldes den afviste form. For læseren står
>   navnene uændret, men som »fra den oprindelige import« i stedet for bundet til bogens post.
> - **Nyt ægteskab på I-11 (valg A):** modellen fandt et ægteskab uden gammel nøgle (sandsynligvis i de genindsatte
>   linjer). Det filtreres fra partsbatchen, så 6c-3 ikke opretter en ny ægtefælle-persona (specens §6). Forslaget
>   står `proposed` uden parter og indgår derfor ikke i ceremoniens maskinelle ægteskabsmængde
>   (`private.relation_decision_set` kræver parter). Det kan tages ind senere med de eksisterende trin
>   (`relation_persona`-batch for nøglen → identitet for ægtefællen → afgørelse og binding), naturligt i 6d.
>
> Gate-afvigelsen er samme type som 6c-1's pilot (7,4 %, decisions 2026-11-01): afviste claims når aldrig basen.

## NOTERET: forslagsbyggeren afviser navne afleveret som `{raw, normalized}` — åben backlog (2026-11-08)

> Fundet i 6c-3's genkørsel (se ovenfor): 3 af 69 claims var `person.name` som objekt med rå og normaliseret form,
> hvor kontrakten kræver tekst (`RUNNER_CLAIM_VALUE_INVALID`). Det kostede 2 genbindinger.
>
> - **Retning (ikke besluttet):** runnerens/forslagsbyggerens kontrakt accepterer formen og bruger den rå tekst,
>   med test og review som kontraktændring. Alternativt strammes prompten.
> - **Hvorfor det er værd at gøre:** fejlen er systematisk, ikke tilfældig, og rammer igen i 1939/6d og senere
>   udgaver. Placering i roadmapet afgøres af projektejeren.

## NOTERET: review-budget for delspec 6c-3 overskredet med én Fable-læsning af specen (2026-11-07)

> B13-overskridelse. Projektejeren bad om et review af udkastet til delspec 6c-3
> (`2026-11-07-trin6c3-a6b-resten-design.md`) før planen. Fable: NO-GO, 12 fund (3 HIGH: komparatoren, ægteskabernes
> genbinding kræver DDL, ingen kvitteringstabel), alle afvejet og indarbejdet (specens §10). Budgettet for resten af
> 6c-3 er uændret: én Codex-runde på spec+plan, én på diffen.

## NOTERET: 1939's datoer uden punktum efter dagen får årsgrænser — åben backlog (2026-11-07)

> Fundet ved 6m del 2's stikprøve (person 1080, »8 Okt. 1746«). `validate.derive_date_info` afgrænser kun formen
> »8. okt. 1746« (punktum efter dagen); 1939's form »8 Okt. 1746« falder tilbage til hele året (`1746-01-01` –
> `1746-12-31`). Teksten (`date_raw`) er rigtig; det er intervallet, søgning og sortering bruger, der er for groft.
>
> - **Målt** på en prod-kopi fra 7/11 (før 6m del 2's A, stand-in `_6m3`): af påstandene med `date_raw`, citeret af
>   1939 (kilde 3), har 261 af 1.301 årsgrænser, heraf 187 hvor teksten har dag og måned. Kilde 1 (2018-20): 2 af 3.171.
>   7 af 6m del 2's 9 rettede datoer har årsgrænser (den gamle påstand havde de samme).
> - **Ikke en regression:** 6m har ikke ændret grænserne; de stammer fra 1939's import.
> - **Retning (ikke besluttet):** parseren lærer 1939's form; grænserne rettes som en evidensbåret rettelse (ny
>   påstand eller en ceremoni som 6c-2's), ikke ved direkte UPDATE (invariant 1). Placering i roadmapet afgøres af
>   projektejeren.

## BESLUTTET: trin 6m del 2 — skriveveje for faktaforslag (2026-11-07)

> Del 1 er i prod (decisions 2026-11-06). Del 2 skal give projektejerens læsning af bogen en vej ind i databasen for
> de faktaforslag, modellen markerede, uden at overskrive påstande
> ([plan](superpowers/plans/2026-11-07-trin6m-del2-faktaforslag.md),
> [spec](superpowers/specs/2026-11-05-trin6m-modelgennemgang-1939-design.md) §4.4).
>
> - **Fuld del 2 frem for en minimal del 2 uden DDL** (projektejeren 7/11).
> - **Ny generel skrivevej `red_ret_forslag`** (blok 6m-a): opretter en ny `proposed`-version af et forslag med en
>   menneskeligt godkendt værdi (`method='menneske-laesning-v1'`, `derivation_kind='human_judgement'`). Kontrollen af
>   bindingen er udskudt til commit (`FORSLAG_BINDING_TABT`), så et genåbnet, bundet accepteret forslag genbindes i
>   samme transaktion. Basis `menneske-laesning-v1` er reserveret i `red_decide_interpretation`.
> - **Genåbning kun ved udtrykkeligt `F`:** et `F` på kortet må genåbne en afgørelse fra 6c-2; kortet viser den
>   tidligere afgørelse. Uden `F` står afgørelsen.
> - **Samlet `F` for de klasser, der ikke ændrer databasens værdi** (svarfil side 1001): `VERSION` (forslaget får
>   bogens læsning og forbliver `proposed`) og `BIND` (fakta, hvor databasen allerede siger det samme som bogen, får
>   1939 som kilde). Projektejeren ser kun kortene for `RET_OG_BIND`, hvor databasens værdi rettes. Foreløbige tal,
>   målt 7/11 på en prod-kopi fra 6/11 (før del 1's B-ceremoni; forslag uændret af den): VERSION 56, BIND 23,
>   RET_OG_BIND 14, SPÆRRET 4 (navn forkortes 2, dato uden grænser 1, mål bundet af anden 1), rapport 144. De
>   genmåles mod prod, før svarfilen skrives.
> - **Registreres til 6c-3/6d uden skrivning:** relationer, omtaler og hændelser; `BEGGE` (62, heraf 41 titler; input
>   til 6c-3's spørgsmål om et svar »begge rigtige«) og `TVIVL`.
> - **Ændrer decisions 2026-11-06:** de 13 1939-narrativer uden record-binding og de 39 tekstrettelser uden
>   læsertekst at rette (38 på 14 poster uden narrativ, 1 på et narrativ, der kun må trækkes tilbage) flyttes fra del 2 til **6d**. Målt: der er ingen skrivevej under kontrakt v2 uden placements
>   (`red_upsert_narrativ` afviser DAA-kilder med `NARRATIVE_RECORD_REQUIRED`), og 1939 får først placements i 6d.
>   6d ejer dem; færdigbevis: »de 13 har record-binding og er læst efter spor B«.
> - **I prod 2026-11-07** (PR #303, `database-current-state.md` §22): prod-målingen gav de samme tal som de foreløbige
>   (VERSION 56, BIND 23, RET_OG_BIND 14, SPÆRRET 4, rapport 144); projektejeren svarede F på alle 14 kort.

## BESLUTTET: trin 6m (modelgennemgang af 1939) indsættes mellem 6c-2 og 6c-3 (2026-11-06)

> 6c-2 er i prod 2026-11-06 (tilstand d). Dens kort dækkede kun 150 af 1939's 2.774 forslag, og øvelsen 5/11 viste, at
> en model finder OCR-fejl, der ellers kun findes ved at læse hele bogen (spec §1, §3).
>
> **Beslutning:** trin 6m indsættes i roadmappets trin 6 mellem 6c-2 og 6c-3
> ([spec](superpowers/specs/2026-11-05-trin6m-modelgennemgang-1939-design.md), PR #299; plan del 1, PR #300).
>
> - **Vej (a)** (projektejeren 5/11): spor B retter *læserteksten* (narrativet) via
>   `red_revider_publiceret_person_narrative_record`; klausuler, forslag, afgørelser og 6c-2's bindinger rører sig ikke.
>   Kildeteksten rettes kun sag for sag (svaret `K`), fordi en tekstrevision erstatter alle postens forslag, også
>   godkendte.
> - **Del 1** (denne gren): værktøjet, hele modelkørslen (spor A og B), projektejerens B-kort og ceremonien for
>   læsertekst. **Del 2** (senere plan): A-kortene, ny DDL for en forslagsversion med menneskelig læsning (spec §4.4),
>   kildetekstsagerne fra `K` og skrivevejen for narrativer uden record-binding.
> - Modellen er Opus-underagenter i Claude Code under afgrænsningen i decisions 2026-11-05 (filter, ingen interne id'er,
>   svar kun som antal). Modellen foreslår; projektejeren afgør.
> - **Filteret gælder databasens værdier, ikke forslagene** (projektejeren 6/11, ændrer spec §4.2.1): 221 forslag om 111
>   personer uden fødsels- og dødsår i databasen går til modellen *uden* databasens værdi for personen, i stedet for at
>   gå udenom. Modellen læser alligevel bogens tekst om dem i spor B, og forslagene er udtrukket af samme tekst; det,
>   filteret beskytter, er databaseværdier, der kan stamme fra senere udgaver.
> - De 13 1939-narrativer uden record-binding kan ikke knyttes til en post (1939 har ingen placements før 6d) og går
>   derfor ikke til modellen i del 1; de står i eksporten til del 2 (flyttet til 6d 2026-11-07, se ovenfor).
> - **Grænsen for projektejerens gennemgang gælder pr. del** (projektejeren 6/11 efter piloten, ændrer spec §4.3.3):
>   piloten (bid 1 af 24) gav 22 svarbare tekstrettelser og 7 markerede faktaforslag, dvs. ca. 530 + 170 punkter i
>   alt. Del 1 retter kun læsertekst; faktapunkterne vises på del 2's kort og tæller ikke i del 1. Projektejeren
>   godkendte ca. 530 tekstpunkter i flere omgange; vagten i `saml` er 600 B-grupper.
> - **Samlet svar på de billedbekræftede rettelser** (projektejeren 7/11): efter at have godkendt alle 328 rettelser på
>   kortside 1-8 (heraf 63 i tvivl, ingen afvist) besluttede projektejeren L på alle 224 rettelser, modellen så på
>   sidebilledet, på side 9-15. Beslutningen ligger som én svarfil med sidenummer 1001 og kildenoten ved de øvrige
>   svar, bundet af manifestet og GO-koden. Projektejeren besluttede samme dag L også på de 54 tvivlsrækker på
>   side 9-15 (svarfil 1002), så alle 606 svarbare rettelser er L; tvivlsrækkerne er ikke kontrolleret mod
>   sidebilledet af nogen, men på side 1-8 holdt alle 63 tvivlsrækker.
>   Modellens forslag bliver kun til en rettelse gennem denne udtrykkelige beslutning, ikke af sig selv.

## BESLUTTET: tekst fra DAA 1939 må sendes til en model som beslutningsstøtte — bogens personer lever ikke (2026-11-05)

> Spørgsmålet opstod før 6c-2's ceremoni 4: 121 persona-kort med 150 felter skal besvares af projektejeren, og
> projektejeren spurgte, om en model kan hjælpe. Invariant 8 og `CLAUDE.md` forbyder at sende arbejdsmappernes prosa
> til en model, fordi den omtaler levende personer. DAA 1939 rummer personer født senest 1936.
> **Projektejeren oplyser:** den ældste nulevende Reventlow er født i 1946, så ingen af bogens personer lever.
> Databasen kan ikke vise det selv: på en prod-kopi (5/11) er `person.levende` false for alle 559 personer bundet til
> 1939, men 28 af dem, født 1900 eller senere, har intet dødsfaktum (16 født 1915 eller senere, den yngste 1936).
> Kilden er altså projektejerens viden, ikke data.
>
> **Beslutning:** tekst fra DAA 1939 (poster, posttekst, 1939-forslag og deres kontekst) må sendes til en model som
> beslutningsstøtte. Afgrænsning:
>
> - Kun 1939-tekst og værdier om personer i 1939-bogen. Andre udgaver (2018-20, præsenslisten 2012-14) er uændret
>   omfattet af invariant 8.
> - Databasens værdier kan stamme fra senere udgaver. Kortenes familieliste kan derfor rumme personer født efter 1939
>   (børn, børnebørn), som kan leve. Et modelinput bygges af et script, der kun medtager personer født senest 1939
>   eller med dødsfaktum; andre udelades. Modellen læser kun det input, aldrig `~/.private` eller arbejdsmapperne
>   direkte.
> - Modellen foreslår; projektejeren afgør. Modellen skriver aldrig i et ark eller i databasen, og et
>   modelforslag er ikke et `human`-svar.
> - Projektejeren bekræftede (5/11), at oplysningen også dækker ægtefællerne i bogen.

## BESLUTTET: »højst én gældende binding pr. påstand« under samtidige REPEATABLE READ-kald — åben backlog + driftsregel (2026-11-04)

> Codex-reviewet af 6c-2 (T12) fandt, at 6c-2's nye værn `ALREADY_BOUND_OTHER` (en påstand bindes kun af én
> fortolkningsnøgle) kan omgås, når to transaktioner binder forskellige nøgler til samme påstand samtidig, og mindst
> én kører `REPEATABLE READ`: låsen serialiserer kaldene, men fornyer ikke snapshottet, og unikhedsindekset dækker kun
> (fortolkning, mål). `transfer_pack.py` (bindingstrinnet) vælger `REPEATABLE READ` og binder via batch-RPC'en, der
> også kan kaldes af `authenticated`-redaktion; redaktørfladen kalder den ikke. Efterkontrollerne opdager kun
> bagefter (`MAAL_FLERE_BINDINGER`). 6c-2's egen ceremoni (én session, `READ COMMITTED`) er ikke ramt, og værnet
> fandtes ikke før 6c-2, så det er ikke en regression. **Projektejeren valgte:** åben backlog; rettes i en senere lille
> PR (batch-RPC'en kræver `READ COMMITTED`, transferens bindingstrin tilpasses, to-sessionstest). **Driftsregel indtil
> da:** ingen anden binding, overførsel eller redaktion mod de berørte fakta, mens en ceremoni eller en overførsel med
> bindingstrin kører.

## BESLUTTET: 6c-2's afgrænsning — A6b-resten bliver 6c-3; fjerde svar »forkert person«; linjeskift-rettelse uden kort (2026-11-02)

> Projektejeren i spec-runden for 6c-2 (`docs/superpowers/specs/2026-11-02-trin6c2-1939-bundet-til-bogen-design.md`).
> **Mål:** 1939-fakta bundet til bogen i læseren; fakta pr. udgave er fortsat 6e. **6c-3:** A6b-resten for 2018-20's
> 10 poster skilles ud og kører efter 6c-2 med eget B13-budget; overordnet spec §6 pkt. 7's begrundelse (»hvor
> runneren alligevel kører«) holder ikke, da runneren kørte i 6c-1. **`NO_FACT`** (personer uden navnepåstand m.fl.)
> venter på opret-benet og står synligt uafklaret. **Fjerde svar** ud over overordnet spec §6 pkt. 2's tre: »forkert
> person« (`P` / `P <person-id>`) pr. persona; kortene grupperes pr. persona, så en navnefælle-fejl kan ses på dato og
> titel. **De 70 datoer med linjeskift i importens `date_raw`:** deterministisk transskriptionsrettelse (mellemrum
> samles) af 1939's egen påstand uden kort, originalen i journalen — en afvigelse fra §6 pkt. 2's krav om et svar pr.
> rettelse, begrænset til påstande som alene kilde 3 citerer og som er eneste mål for et datoforslag. **Retning 2's
> ubekræftede identiteter** (ca. 440) behandles som alle andre; stikprøven på 20 stratificeres med 10 blandt dem. **Identitetsflytning** (kort 122 og
> `P <id>`) flytter også postens narrativpublicering til den nye person, så prosa og fakta står samme sted; kan
> narrativvejen ikke det uden ny DDL, falder 6c-2 tilbage til at udskyde flytningerne. **Faldet til (c) samme
> dag:** narrativvejen kræver accepterede placements, og kilde 3 har 0 (de kommer i 6d; målt i prod, Codex-runden på
> spec+plan). Kort 122 og `P`-svar sætter identiteten `unresolved` med `ønsket_person_id`; narrativet bliver stående som
> 6c-1's F; flytningen sker i 6d.

## BESLUTTET: 1939's identiteter (6b's C) — C3-bindingen er identiteten, kun konflikter på kort (retning 2) (2026-11-02)

> Øvelsen af 6b's ceremoni C gav 550 kort mod et loft på 90. Projektejeren valgte 2026-11-01 retning 2 blandt tre (ret
> C's regler: ~445 kort; C3-binding som identitet; udskyd 1939's identiteter). **Automatisk** på den publicerede
> C3-binding (oprindelsen `publication_binding`): `enig`, `svag` (alle årsager; `partner_hoejere` og `under_margin` er
> målt til bindingspersonens egen `samme_som`-partner) og `ingen_kandidat` (ingen kandidatrækker). **Kort:** `uenig`,
> `navnefaelle` og, efter måling og projektejerens valg 2026-11-02, de 45 personas med kandidatrækker, hvor
> bindingspersonen ikke er med (klassificeres `uenig/egen_ikke_kandidat`). Stikprøven på 20 trækkes blandt de
> automatiske; ét F/U stopper C. Loftet hæves til 125 (forventet 124). Konsekvens: ca. 440 personas, heriblandt de 61
> fra `excluded` poster, får identitet på C3-bindingen fra august uden at generatoren bekræfter den; udfaldet står i
> evidensen, så 6c-2 kan tage dem op. Delspec 6c-1 §4.8; 6b §4.3 pkt. 3-6 er ændret for 1939.

## NOTERET: review-budget for 6c-1 overskredet med én Codex-runde på retning 2's diff (2026-11-02)

> B13-overskridelse. Retning 2 ændrer C's klassifikator og writer efter, at 6c-1's to runder er brugt. Én Codex-runde
> (`gpt-6.1-sol`, Opus afvejer) på diffen før prod.

## BESLUTTET: delspec 6c deles i 6c-1 (runner + 6b's identiteter) og 6c-2 (kontrol, rettelse, binding) (2026-11-01)

> Projektejeren 2026-11-01: 6c deles i to, identiteterne først. **6c-1** kører runneren på 1939's tilladte poster,
> lægger forslagene i prod og kører 6b's ceremoni C. **6c-2** rummer kontrolmodellen på 1939's forslag,
> rettelsesvejen, bindingerne, vej B og A6b-resten for 2018-20 (overordnet spec §5 6c, §6 pkt. 2, 5 og 7). Rækkefølgen
> i den overordnede spec er uændret; delingen justerer kun grænsen (»grænserne kan justeres i delspec'erne«). Hver
> halvdel får sit eget B13-budget: 1 Codex-runde på spec+plan og 1 på diffen før prod. Begrundelse: én 6c ville samle
> syv leverancer og en ceremoni fra 6b bag én spec, så intet kom i prod, før det hele var færdigt.
> Delspec: `docs/superpowers/specs/2026-11-01-trin6c1-runner-og-identitet-design.md`.

## BESLUTTET: 6c-1 — restrisikoen i 1939's eligibility accepteres; lokal Postgres beholder `trust` i 6c-1 (2026-11-01)

> Projektejeren godkendte delspec 6c-1 og valgte anbefalingerne i §8 pkt. 1-2. **Eligibility:** politikken
> `exclusion-1939-v1` (årstal ≥ 1915 hvor som helst i posten, streng + OCR-tolerant læsning; levende/privat/staged
> hovedperson, `samme_som`-partner eller familiemedlem) er værnet. Restrisikoen — en levende slægtning nævnt i prosaen
> uden et årstal, reglen kan finde — accepteres som for 2018-20's 488 poster. **`trust`:** den lokale Postgres skifter
> ikke til `scram-sha-256` i 6c-1; Seatbelt-profilens spærring af socket og TCP og `gate-access-test.sh` før hvert
> rigtigt kald er værnet (review 35 P1 (2) står åben som egen opgave efter trin 6).

## NOTERET: 6b's ceremoni C kan køres igen efter fortrydelse (2026-10-31)

> Afsluttende review I2: efter `red_reverse_reimport_publication` gik personaerne før til den menneskelige webkø, og en
> ny C døde på versionskonflikt. Projektejeren valgte genkørsel. En *fortrudt publikationsidentitet* er en
> identitetsrække i `superseded`, hvis seneste overgang er fortrydelsen af en `publication_identity`-batch
> (`private.publication_identity_reverted`: den fortrudte batch, dens reversal-hændelse og C's kvittering for den
> forrige version). Den tæller som ingen identitet i køvagten, finalize's kontrolmængde og stikprøvens population. Den
> eneste kerneændring er snæver: oprindelsen `publication_binding` godtager en version ≠ 0, når og kun når identiteten
> er en fortrudt publikationsidentitet. C-writeren håndhæver det samme for alle udfald (også `human`/S/F/U). Den eneste
> udgang for en ventende persona er en ny C (controller-beslutning efter I2-reviewet): mens den venter, er den skjult i
> webkøen og spærret for `red_afgoer_source_persona`, så 6b har ingen menneskelig nødudgang. Kan C ikke gennemføres
> igen, forbliver personaerne skjulte, indtil en ny beslutning tages. Tilstandsmodel og andre kaldere er uændrede.
> Spec §6; `db-migrations.sql` blok »trin 6b opfølgning: C kan genkøres efter fortrydelse«.

## NOTERET: 6b's identitetswriter kalder kernen med `human` direkte (2026-10-31)

> 5a §4.2 siger, at oprindelsen `human` kun kommer fra `red_afgoer_source_persona`. I trin 6b skriver
> `publication_identity` også projektejerens S/F/U fra kortarket med `human` (`basis='human_sheet'`, arkets hash og
> linje), fordi wrapperen ikke kan sætte `reason` (`publication_binding_disputed`, `unknown`) og afviser personas, der
> venter på kontrol. Kernens krav til `human` er uændrede. Plan: `2026-10-31-trin6b-identitet.md` Task 6.

## NOTERET: review-budget for delspec 6b overskredet med én Codex-runde på specen (2026-10-31)

> B13-overskridelse. Projektejeren bad om et review af udkastet til delspec 6b
> (`2026-10-31-trin6b-identitet-design.md`) før planen. Codex (`gpt-6.1-sol`): NO-GO, 11 fund, alle afvejet og
> indarbejdet (specens §10). Budgettet for resten af 6b er uændret: én runde på spec+plan, én på diffen.

## BESLUTTET: I-84 parkeres i trin 6; B7 som deklareret tekstform pr. udgave (2026-10-29/30)

> Projektejerens valg 2026-10-29 (I-84). B7 er mit valg i delspec 6a
> (`2026-10-29-trin6a-klausuler-og-kildetekst-revision-design.md` §4.1 og §5); projektejeren sprang de
> afklarende spørgsmål over og bad om bedste skøn. Projektejeren godkendte delspec 6a som helhed, herunder B7,
> 2026-10-30.

1. **I-84 parkeres.** Den genfundne linje ligger uden for postens forekomstspænd (mellem I-84 og I-85), så en
   rettelse kræver grænserevision (ny forekomst og nyt anker). Den gør publicerede narrativer `stale_published`
   og rammer alle læsere af ankre. Posten har 0 fortolkninger, og narrativet har linjen siden A6b. I-84 får en
   synlig disposition; grænserevision følger opret-benets spor (B4). *Justerer* posten 2026-10-28 pkt. 2: trin 6
   retter 10 af de 11 poster.
2. **B7 besluttet:** helpostens tekstform deklareres pr. udgave i profilen (`raw` for 1939,
   `folded_projection` med projektionsregel og version for 2018-20). Basen håndhæver nøjagtige offsets for `raw`.
   Sammenligning på tværs af udgaver går kun gennem `narrative_norm_v1`, og ingen tekst genskrives. *Lukker*
   2026-10-27 pkt. 7 (B7).

## NOTERET: review-budget for delspec 6a overskredet med én Fable-læsning (2026-10-29)

> B13-overskridelse. Projektejeren bad om reviews og gav ja til Fable 2026-10-29. Fable læste delspec 6a
> (`2026-10-29-trin6a-klausuler-og-kildetekst-revision-design.md`) adversarialt før planen: GO med rettelser,
> 12 fund (heriblandt 7 familiebindinger, som drifttjekket ikke dækkede). Budgettet for resten af 6a er uændret.

## BESLUTTET: 5c-2 + B11's efterkontrol rettes uden ny DDL (vej A); set-baseret bindingstjek i trin 6 (vej B) (2026-10-29)

> Projektejerens valg 2026-10-29. Runbook: `docs/runbooks/5c2-b11-prod.md`; tilstand: `database-current-state.md` §16.

**Baggrund:** Blokken blev committet i prod, men målingen efter stoppede på prods `statement_timeout` (2 min) i
`assertion_binding_current`: hvert bindingstjek læser `private.interpretation_current` (~130 ms pr. kald i prod mod
~3 ms på stand-in'en). Læsernes kald holdt (koordinater 0,7 s; fakta for én person typisk under 1 s), men hele
målingen tog ~3 min og RPC-gatens bidder på 500 personer over 80 s.

**Besluttet:**
1. **Vej A nu:** målingen hæver grænsen lokalt i sin læse-kun transaktion (`SET LOCAL statement_timeout = '10min'`),
   og RPC-gaten kalder fakta én person ad gangen, som læseren (PR #278 og docs-opfølgningen). Ingen ny DDL og ingen
   tilbagerulning: projektet har ingen offentlige læsere endnu.
2. **Vej B i trin 6:** bindingstjekket gøres set-baseret, så fakta-RPC'en ikke læser `interpretation_current` én gang
   pr. binding. Det haster med trin 6's bindinger: i dag koster de tungeste personer op til ~1,9 s mod anon-rollens
   grænse på 3 s.
3. **Kontrolleret afbrydelse (B13):** grund: efterkontrollen timede ud i prod; slut: maal + diff og gaten grønne
   2026-10-29; retur: trin 6-spec'en.

## BESLUTTET: A6b afgrænses til narrativerne; kildetekst og klausuler følger i trin 6 (2026-10-28)

> Projektejerens valg 2026-10-28 (»smal nu, resten i trin 6«). Afgrænser opfølgningen i posten 2026-10-27 om de 13
> `NOISE_RE`-linjer (punkt 3). Plan: `docs/superpowers/plans/2026-10-28-a6b-noise-re-narrativer.md`.

**Baggrund:** Posten 2026-10-27 forudsatte, at narrativer *og* klausuler kunne rettes ad »den normale
tekstrettelsesvej«. Kortlægningen og en læse-kun måling på en genskabt kopi af prod 2026-10-28 viste:
- De 12 prosalinjer ligger i 11 poster (I-9 har to; I-11, I-17, I-18, I-32, I-33, I-44, I-84, I-89, III-37, III-129).
  En positionsbestemt regel (kun første ikke-tomme linje efter `### PAGE`) flytter ingen postgrænser: 591 poster, samme
  nøgler, kun de 11 posters tekst ændres. L22 står før første post og forbliver uden for enhver post.
- 10 af posterne har et publiceret narrativ om en afdød person uden hændelser; teksten er uredigeret siden importen og
  kan revideres med `red_revider_publiceret_person_narrative_record` (en ny `narrative_publication_event` med før- og
  eftertilstand; intet overskrives uden audit).
- Kildeteksten (helpost/occurrence) har ingen skrivevej: `source_observation_text`, anker-version 2 og
  `source_record_revision_event` findes i DDL'en uden writer. `clause_revision` kan ikke tilføje tekst og afviser poster
  med fortolkninger; 9 af posterne har 74 fortolkninger.
- III-129 er ubundet (en af 149b's fire `unresolved_text`). Årsagen er ikke de manglende linjer — de mangler både i
  narrativ og kildetekst — og den er ukendt. Der er ingen rettelsesvej for posten.

**Besluttet:**
1. **Nu (A6b):** `segment.py` får en versioneret støjregel (profil `2018-20-v2`, kun sidehoveder); `2018-20` (v1) er
   frosset, så tidligere manifester kan genbygges. De 10 publicerede narrativer revideres i én ceremoni med dump,
   måling og GO; fortrydelse er samme ceremoni baglæns.
2. **Trin 6:** helpostens kildetekst og klausulerne for de 11 poster får linjerne gennem en kildetekst-revision, der gør
   afhængige fortolkninger forældede. Trin 6 skal alligevel kunne gøre forældet; mekanismen bygges én gang dér.
3. **Kendt følge:** efter A6b er `narrative.tekst` ≠ helpostens `verbatim_text` for de 10 poster, indtil trin 6 retter
   kildeteksten. En genkørsel af 149b's komparator vil vise dem. III-129 røres ikke.
   *Omformuleret efter 6c-3 (i prod 2026-11-08):* revisionen har givet de 10 poster nye tekstversioner med de manglende
   linjer, så helpostens gældende tekst (`helpost_text_current`) følger narrativet (byte-ens med generalprøverne; ikke
   målt særskilt i prod). Narrativ ≠ *forekomstens* `verbatim_text` består som kendt, begrundet følge (forekomsten
   ændres bevidst ikke, 6a R13-b), så 149b's komparator viser fortsat de 10.
4. **Review-budget (B13):** to Codex-runder i stedet for én — planen fik NO-GO i runde 1 (6 fund, rettet), og diffen
   reviewes før prod.

## BESLUTTET: projektets mål slutter med trin 6; skalering er en mulig fortsættelse, ikke et mål (2026-10-28)

> Projektejerens afgørelse 2026-10-28 efter spørgsmålet, om reviewets fund (særligt Fables 2-01 og 2-04) kan
> adresseres, så projektet når i mål.

**Baggrund:** Roadmappet fører fra trin 6 (begge referenceudgaver gennem kæden) til trin 7a/7b og videre mod
foreningens samlede data. Reviewet viste, at de egentlige fejl kan rettes på få dage (trin A og B er gjort), men at
skalering kræver to ting, projektet ikke selv råder over: et opret-ben, som endnu ikke er designet (2-01, B4), og et
behandlingsgrundlag for foreningens data, som kræver en jurist (2-04, B10). Foreningens data er desuden kun relevant,
hvis foreningen vil fortsætte.

**Besluttet:**
1. **Projektets mål er PoC'en for Reventlow:** trin 1-6 med trin 6's færdigbevis (begge referenceudgaver gennem samme
   operationer, læseren ser fakta med kildehenvisning (B11), medlemskab fra to kilder (B6)).
2. **Beslutningspunkt efter trin 6:** projektejeren vurderer, om PoC'en leverer værdi for læser og redaktør, og hvad
   en fortsættelse koster. Udfaldet registreres som en ny post her: stop, fortsæt med 7a, eller forelæg foreningen en
   fortsættelse.
3. **Trin 7a og 7b samt foreningens samlede data er en mulig fortsættelse,** ikke en del af projektets mål. 7b og
   foreningens data forudsætter foreningens accept. Opret-benet (B4) og behandlingsgrundlaget (B10's juristdel) hører
   til fortsættelsen og planlægges ikke før beslutningspunktet.
4. **Konsekvens for prioritering:** arbejde, der kun tjener skalering (opret-benet ud over 1939's 16 `[NY]`-records,
   udgavelogik ud af fælles kode (2-02), GDPR på foreningsniveau), tages ikke ind før beslutningspunktet. Visionens krav om
   at metoden *kan* udvides til nye udgaver står uændret.

## BESLUTTET: de 13 `NOISE_RE`-linjer midt på en side — 12 er prosa, der mangler i 2018-20's tekst (2026-10-27)

> Review-handling A6 (fund 1d.3a-03). Ark og konverter i `work/noise-re-13/` (gitignoreret); ark-sha `5dbc5e20d83c…`,
> dispositioner-sha `2b383d0f6dfd…`. Projektejeren bekræftede de forudfyldte anbefalinger.

**Baggrund:** `segment.py`'s `NOISE_RE` (`von\s+R\s*E.*|Ridder\s+.+sønner`) springer linjer over midt i en post. Af 100
træf i 2018-20's rå tekst står 87 lige efter et sideskift (alle korte, uden komma og tal: sidehoveder), 13 midt på
en side.

**Besluttet:**
1. **12 linjer er prosa** (L190, L210, L294, L427, L440, L619, L627, L795, L1284, L1350, L2606, L3430 i
   `work/raw_full.txt`): de begynder midt i en sætning med »von Reventlow …« og mangler i den publicerede
   `narrative.tekst` for kilde 1 og i klausulerne bygget på den.
2. **L22** (»Ridder … sønner«, side 93) er en overskrift, ikke prosa; den forbliver udeladt.
3. **Opfølgning (gate før trin 6, egen plan og GO):** `NOISE_RE` strammes til sidehovedpositionen (lige efter
   `### PAGE`), ny segmenteringsversion, og de berørte narrativer og klausuler rettes gennem den normale
   tekstrettelsesvej. Det er en ændring af prod-data.

## BESLUTTET: helhedsreview trin 1-5 — 13 beslutninger før trin 6 (B1-B13) (2026-10-27)

> Grundlag: `docs/reviews/2026-10-27-trin-1-5/rapport.md` §5 (fase 3) med fund i samme mappe. Projektejeren sagde ja
> til alle hovedsessionens anbefalinger 2026-10-27. Tekstændringer i vision, roadmap og målarkitektur følger i en
> særskilt rettelse (review-handling A4).

**Baggrund:** Reviewet fandt, at kernen (evidenslaget, writeren, klausullaget) holder, men at overførslen til prod er
dyr, at de gamle loadere aldrig blev lukket, at kæden ikke kan oprette noget nyt (2-01), og at læseren ikke ser
resultatet (1a-03). Beslutningerne nedenfor lukker eller udskyder det, før trin 6 specificeres.

**Besluttet:**
1. **B1 — gate 8 omformuleres:** fortrydelse er enten en særskilt, auditeret handling med eget write-set *eller*
   restore af et dateret dump inden for et deklareret vindue, som lukkes udtrykkeligt. Betingelse (2-06): hvert
   restorepunkt findes i to kopier (én uden for maskinen), hashen noteres i `database-current-state.md`, og »dump
   findes og hash passer« er første skridt i enhver ceremoni. Dumpet indeholder levende personer (invariant 8):
   kopien uden for maskinen skal være **krypteret** og ligge et sted, projektejeren selv kontrollerer (fx et krypteret
   eksternt drev) — aldrig ukrypteret hos en skytjeneste. **Valgt 2026-10-27:** projektejerens SFTP-server hos en
   udbyder. Dumpet krypteres lokalt med `age` før upload (`<dump>.age`); den hemmelige nøgle ligger kun hos
   projektejeren (adgangskodemanager / `~/.private/`), aldrig på serveren, så udbyderen kun ser krypterede bytes.
   Serverens adresse og login ligger i `~/.private/`, ikke i repoet. Hashen noteres for både dumpet og `.age`-filen;
   ceremoniens første skridt tjekker den lokale kopi og den eksterne fils størrelse og hash. Én prøvegendannelse
   (hent, dekryptér, `pg_restore --list`) udføres, før reglen bruges første gang. Scriptet bygges med trin B's
   ceremoni. *Formaliserer* restore-only-posterne 2026-09-17,
   2026-09-23 og deres efterfølgere (1a-04: ni steder).
2. **B2 — genspilspakken droppes som standard:** prod-skrivning sker i 5c-1's form (frisk dump → kørsel mod prod med
   `--jeg-mener-det` → før/efter-måling med nøglede digests). Indholds-id'erne (2026-10-21) beholdes. *Afløser*
   »hele 2018-20 køres i restoren og overføres samlet« (2026-10-01) som mønster for nye trin.
3. **B3 — trin 7 deles:** 7a = ny udgave af samme slægt (identitetsafstemning mod eksisterende bestand); 7b = ny slægt
   fra ingenting. Kandidat-årbog vælges, før trin 7 specificeres.
4. **B4 — opret-benet specificeres før 7b**, med 1939's 16 `[NY]`-records (#160) som første rigtige prøve. *Afløser*
   »promotion er binding, ikke oprettelse« (2026-09-06 pkt. 6) som princip for 7b; for trin 4 gælder det fortsat.
   Rækkefølge: efter trin 6.
5. **B5 — de gamle loadere fryses:** `load_daa.R` er lukket ved kontrakt v2 (porten er frysningen);
   `post_load_fixup.R` og `backfill_slaegtled.R` får samme port og kræver `--jeg-mener-det`. CLAUDE.md og
   `daa-extract/SKILL.md` peger på evidenskæden, ikke loaderen. Genåbning kræver en ny post her. *Afløser* SKILL.md's
   »fremadrettede loader« og lukker kursskiftet i #240-posten (2026-10-26).
6. **B6 — medlemskab fra en anden kilde bliver `corroborated`, ikke `conflict`** (1d.1-07). Specificeres i trin 6.
7. **B7 — `verbatim_text`'s betydning på tværs af udgaver er *ikke* besluttet;** den afgøres i trin 6-spec'en
   (1d.3a-01).
8. **B8 — kontrolmodellens stikprøve er en røgtest:** forsegling, hash-bundet trækning og `-v2`-trækning bortfalder;
   »én fejl stopper« og stikprøvens størrelse består. *Justerer* 2026-09-27; »ingen fulde afgørelsesark« består.
9. **B9 — `schema.sql` bringes i paritet ved håndportering nu** (RED-8: 17 kroppe, 16 tabeller; 1b-01). At generere
   skemaet fra en migreret base (1b-05) er en særskilt beslutning efter trin 6.
10. **B10 — GDPR ved skalering:** udelukkelsen fra modelkald strammes fra »afdød« til »død før (indeværende år − 10)«.
    Behandlingsgrundlaget (2026-09-06 pkt. 5) afklares med en jurist på foreningsniveau, før foreningens data
    behandles. Det standser trin 7, ikke trin 6.
11. **B11 — læserværdi er en del af trin 6's færdigbevis:** fakta med kildehenvisning i persondetaljen (1a-03),
    leveret sammen med 5c-2.
12. **B12 — genbekræftet:** OCR-rettelse er ikke en ny påstand (`docs/superpowers/specs/2026-07-26-person-ocr-kvalitetsark-design.md:38-40`)
    og strider ikke mod visionens »originalen er uforanderlig« (2026-08-25): originalen bevares i
    `import_korrektion` og `change_event`. Ingen ny beslutning; CLAUDE.md's invariant 1 skal nævne undtagelsen (1a-08).
13. **B13 — review-budget og kontrollerede afbrydelser håndhæves:** hver spec har én linje med sit review-budget;
    overskridelse eller en afbrydelse som #240/#248 kræver én linje her (grund, slut, retur). *Håndhæver*
    2026-09-03 og 2026-09-23.

## BESLUTTET: #150 trin 5c-1 — overskrifter som strukturelle forekomster; legacy-ledger; membership gælder kun ved passende tilstand (2026-10-26/27)

> Spec `docs/superpowers/specs/2026-10-26-trin5c-placement-membership-design.md` (Fable-reviewet), plan
> `docs/superpowers/plans/2026-10-26-trin5c-placement-membership.md` (Codex/Opus-reviewet), runbook
> `docs/runbooks/150-placement-prod.md`. Implementeringen Codex-reviewet (r1 NO-GO → Opus-dom: GO efter rettelser).

**Baggrund:** 2018-20's slægt, linje og generation lå kun i `person_external_id`. Placement-skelettet kunne ikke
opfyldes, fordi bogens overskrifter står *mellem* posterne, mens validatoren krævede en header i postens egen
forekomst.

**Besluttet:**
1. **Overskrifter som strukturelle forekomster (sti ii):** hver overskrift i renditionen er en uankret
   `source_record_occurrence` med én observation af kind `header_linje`/`_slaegtled`/`_kuld`/`_aegteskab` i én
   header-kørsel. Validatoren udvides (den gamle sti i bevares til 1939/trin 6); »nærmeste foregående overskrift pr.
   niveau, et højere niveau annullerer de lavere« står i placementens evidence og efterprøves af
   `private.placement_header_violations` (db-verify og ceremoniens POST), ikke af triggeren.
2. **Maskinel accept kun ved enighed og strukturinvarianter** (5 linjer ↔ 5 entries, fortløbende slægtled og nr. —
   et nr-hul er kun tilladt, når et trykt interval »N.-M.« dækker det præcist — og stigende kuld), plus et
   forælder-barn-krydstjek: barn og forælder i samme linje skal stå præcis ét slægtled fra hinanden. Målt:
   543 maskinelt enige, 37 uenige om kuld (legacy arvede kuld over slægtledsgrænser; 6 gruppelinjer i token-filen),
   11 børn i forælderens slægtled (V-82..V-92: mulig umarkeret slægtledsfald eller forkert relation; **står
   uafklaret i 5c-1** og kan ikke godkendes i token-filen — opfølgning).
3. **Blind kontrolstikprøve** K=20 (stratificeret, fast seed): projektejeren skriver selv slægtled og kuld mod PDF'en;
   arket skal være netop stikprøven, og én afvigelse stopper. Udfyldt 2026-10-27 (20/20 efter én rettelse af en
   forvekslet post, II-1). Arket blev aflæst i dialog med agenten, der anvendte reglens definition (kuld = romertal
   alene på en linje; »X's børn med Y:« = ægteskabsoverskrift), så det bekræfter overskrifternes tilknytning, ikke
   definitionen; projektejeren har efterfølgende bekræftet definitionen mod alle 20 poster og fravalgt en ny blind
   stikprøve. Token-filen (6 × J) er projektejerens egen afgørelse.
4. **Legacy-ledger** `private.legacy_placement_disposition`: tilføj-kun, én disposition pr. legacy-række
   (`mapped`/`retained_legacy`/`archived_by_editor`/`unresolved`) med værdi-hash; en senere ændring af legacy gør
   dispositionen forældet. Legacy røres ikke; `backfill_slaegtled.R` fryses for kilder med dispositioner.
5. **Membership gælder kun ved passende tilstand:** promotionen skriver `member` + `agnatic` med `source_basis` =
   tilstanden (placements, identitetsversion, regelversion) og dens sha; en senere identitets- eller
   placement-rettelse gør den ikke-gældende uden yderligere vagt, og db-verify tæller ikke-gældende som NOTICE.
   5c-2's læsere skal filtrere på gældende. Gifte-ind får aldrig membership; poster uden hovedperson-persona får
   record-placement, men ingen membership.
6. **Revalidering i samme transaktion** af hver publicering, der bliver `stale_published` (målt 498 af 541; de
   publicerede poster, der står uafklaret, ændrer ikke tilstand og kan ikke revalideres) — projektejerens afgørelse
   2026-10-27, spec §4.5 rettet. 0 `stale_published` og uændret eligibility er efterbetingelser.
7. **ACL i prod:** Supabase's DEFAULT PRIVILEGES giver `service_role` EXECUTE på nye funktioner; nye `red_*`-RPC'er
   skal også fratage `service_role`. Placement-blokken retter samme drift på #248's `red_genaabn_relation_interpretation`
   (fuld db-verify mod en kopi af prod: `EVIDENCE_PUBLIC_RED_ACL_DRIFT`).
8. **Ceremoniens ydelse:** `ANALYZE` efter hver skrivefase og materialiserede view-joins; uden dem tog øvelsen
   21 min (tomme-tabel-planer), med dem ca. 70 s.

## BESLUTTET: #248 — to navnefælle-ægtefæller rettes; genåbning ved familieskift bygges (rute A) (2026-10-26)

> Issue #248 (kommentar 2026-10-26). Projektejerens svar på to hash-bundne ark: GO 248 `1556cec6…` (F, F) og
> navnefælle-kontrollen `b7ada21b…` (6 × V). Runbook: `docs/runbooks/fix-248-identitet-prod.md`. Ruterne er
> reviewet af en uafhængig Fable-reviewer (GO til A med ændringer).

**Baggrund:** #248's to »N°«-afvigelser er ikke forkerte familienumre. I begge poster har bogen to ægteskaber med
navnefæller (Iwan 3°/4°: to Margaretha von Rantzau; Abel 1°/2°: to Hans von Rantzau), og 2b-i's ægtefælleark
(ark 9 i GO 2, `6ff659f4…`) forudfyldte »S = kandidat nr. 1« og viste kun kandidat 1. Begge ægtefæller blev
derfor afgjort til samme person, og 4°/2° blev bundet til 3°/1°'s familie. Læseren viser kildeteksten på den
forkerte, offentlige familie. Familienumrene er rigtige (projektejerens afgørelse 2026-10-20 holder). Et tjek af
alle 16 accepterede identiteter med en navnefælle blandt kandidaterne fandt ingen flere fejl.

**Besluttet:**
1. **Skridt 1 nu (rute C, ingen DDL):** de to ægtefæller afgøres igen til partneren i den ubundne familie
   (kandidat nr. 2) med `red_afgoer_source_persona` og GO 248's arkkontekst (`fix_248_identitet.sql`). Den gamle
   binding holder op med at gælde, så kildeteksten forsvinder fra den forkerte familie. Ægteskaberne står
   derefter `accepted` uden binding; #248 holdes åben, til de er bundet.
2. **Rute A bygges:** en genåbning af et accepteret ægteskab, når dets nuværende tilstands familie ≠ familien i
   afgørelsen. Den nye version er `proposed`, og den eksisterende afgørelses- og bindingsvej binder den til den
   rigtige familie; den gamle binding bliver historik. Det lukker hullet, som 2b-i-spec'en (§13 pkt. 1) udskød til
   2b-ii, og som 2b-ii ikke leverede. 2b-i-beslutningens punkt 2 præciseres: ingen genbinding til en anden familie
   *uden en ny version*. Egen spec; DDL- og dataceremoni.
3. **Rute B fravalgt** (løsne `RELATION_PROMOTION_REBIND_FAMILY_CHANGED`): den gemte afgørelse ville sige den
   gamle familie, mens bindingen sagde den nye.
4. **Forebyggelse med i A's DDL:** bindingstilstanden skal være fail-closed, når to ægtefællepersonas i samme post
   er afgjort til samme person (maskinvejens `FAMILY_CORROBORATION_DOUBLE_TARGET` har ingen modpart på
   menneskevejen). Identitetsark skal vise, når kandidat nr. 1 allerede er partner i posten, og tunge
   prod-rettelser bruger ikke-forudfyldte ark.
5. **Kendte følger af skridt 1:** to gældende `ordinal_afvigelse` bliver uden binding; kun to rækker i
   `source_persona_identity_event` (målt over alle tabeller i public og private); 0 kanonisk delta. Ingen
   fortryd-vej; dumpet før skrivning er nødudvejen.
6. **Præcisering af punkt 4 for ægtefællearket (spec §3.3, rute A):** arket forudfylder ikke et svar, når kandidat
   nr. 1 også er kandidat nr. 1 eller accepteret identitet for en anden ægtefælle i samme post
   (`post_rivals` > 0 i `spouse_exception_projection`). Linjen får en advarsel og står `?`, og et ark med `?`
   afvises (`SHEET_UNANSWERED`), før der skrives SQL. Ark uden navnefæller er byte-identiske med før. Runbook for
   rute A: `docs/runbooks/248-genaabning-prod.md`.

## BESLUTTET: #240 — de 5 dobbeltfamilier samles; vielsespåstanden flyttes, ikke slettes (2026-10-26)

> Issue #240. Projektejerens valg i chatten (valg A). Runbook: `docs/runbooks/fix-240-dobbeltfamilier-prod.md`.
> Scripts: `.claude/skills/daa-extract/scripts/fix_240_*.sql`. Reviewet af en uafhængig Opus-reviewer før scripts.

**Baggrund:** 5 par står hver i to familier: én med børn og én tom (188/11, 282/256, 354/363, 361/371, 377/372).
Indlæseren oprettede én familie og én vielse pr. ægtefælles post, når posterne henviste til hinanden. Fordi
`relation_binding_state` er fail-closed ved mere end én familie, kunne 7 ægteskaber fra 2018-20 (par 1, 3, 4, 5)
ikke bindes; de stod som `proposed`. Målt på en kopi af prod efter GO 2: den tomme familie har 0 børn, samme
partnere (ordinal 1), kun noter og (par 2-5) ét vielsesfaktum, der peger på den. Intet andet i public/private
henviser til den.

**Besluttet:**
1. **Familien med børn overlever.** Den tomme families noter (indlæserens kildenoter) flyttes til den.
2. **Vielsespåstanden flyttes som endnu et belæg** (valg A). Dato, sted, værdi og kilde er ens, men citatet er
   den anden ægtefælles post, altså et selvstændigt sted i bogen. Påstanden og dens citat flyttes til familiens
   vielsesfaktum; familiens konklusion beholder sin valgte påstand. Kun den tomme families konklusion og det nu
   påstandsløse faktum slettes. Invariant 1 holdes; konventionen »én påstand pr. vielse« er ikke et krav i
   skemaet, og promotion kræver kun ét vielsesfaktum pr. familie. Fravalgt: at slette påstanden som dublet.
3. **Ægteskaberne afgøres maskinelt bagefter**, med samme RPC'er som GO 2's decide- og bind-skridt
   (`red_decide_relation_interpretations`, `red_promote_relation_interpretations_batch`), og kun når
   beslutnings- og promotionsmængden er netop de 7 i den samlede familie. Webfladen afgør ikke ægteskaber.
4. **Kendt følge: 2018-20's kontrolkørsel beregnes nu som `failed` (`kandidatinput_aendret`).** Den er brugt op:
   korroborationen af de 174 identiteter skete i GO 2, hændelserne står `sealed → passed`, og kun
   `red_evaluate_identity_control_run` og `red_corroborate_family_identities` læser den beregnede status (ingen
   af dem kaldes fra web, og der er intet tilbage at korroborere). Afgørelser læser kun forseglingen. En fremtidig
   evaluering vil skrive `failed`; det er forventet og ikke en fejl.
5. **Fortryd** (`red_fortryd_change_set`) er byte-trofast, men kun indtil ægteskaberne er afgjort; bagefter ville
   den genskabe en anden familie under 7 accepterede tolkninger.
6. **Synlighed:** par 2's familie med børn er ikke offentlig (et medlem er ikke offentligt), mens den tomme var.
   Efter sammenlægningen ser anonyme læsere ikke længere parrets vielse og noter. Strammere, i tråd med
   invariant 8.
7. **Prod:** én session i projektejerens shell (`18-fix-240.sh`): måling → dump → dubletreglens DDL (#260) →
   måling → sammenlægning → ægteskaber → måling. Før 1939's kandidatkørsel registreres, så 1939 ser én familie
   pr. par. Grundårsagen i indlæseren rettes ikke nu (`load_daa.R` er historisk; genimport går gennem
   evidenskæden), men en genindlæsning med den gamle indlæser ville genskabe dobbeltfamilierne.

## BESLUTTET: #151 — dubletreglen: familiens post vinder, uafklarede dubletter venter på redaktøren (2026-10-25)

> Retter punkt 6 i GO 2-beslutningen nedenfor. Spec 5b §23.4 (rettelse samme dato). Projektejerens valg i chatten.

**Baggrund:** Et dubletsvar på kontrolarket (`1=3`: »de to personposter er samme individ, og ægtefællen er
ham/hende«) bandt identiteten til den laveste visningsplads. Pladserne blandes pr. stikprøve, så udfaldet var
tilfældigt; i GO 2 blev ét ægteskab derfor stående som forslag (252 bindinger, ikke 253). 1939 har langt flere
navnefæller.

**Besluttet:**
1. **Den post, der står i familien, vinder:** bindes til den dubletpost, der står som partner i en familie med
   hovedpersonen (`persona_family_context`). Det er netop den post, ægteskabet kan bindes til. Punkt 6's »bedst
   rangerede« er kun reserven.
2. **Ingen eller flere i familien ⇒ sag til redaktøren:** identiteten bindes til den bedst rangerede kandidat
   (uafhængig af visningspladsen), evidensen får `duplicate_binding = 'rank'` og `duplicate_family_matches`, og
   `relation_binding_state` binder ikke ægteskabet maskinelt. Redaktøren afgør identiteten igen i den eksisterende
   identitetskø (filter `duplicate_unresolved`, årsag »dublet uafklaret«); den nye evidens frigiver bindingen.
   Ingen ny webflade. Reserven vælger aldrig hovedpersonen selv; `duplicate_family_matches` er `null`, når
   familiekonteksten mangler (hovedpersonen er ikke afgjort).
3. **Kontrolkørslen holder:** status læser arkets afgørelse som hændelsen for den samplede version + 1. »Den seneste
   status er autoritativ« (5b §7.2) gælder fortsat, med én undtagelse: en senere accepteret afgørelse, der peger på
   en af de poster, mennesket selv nævnte som samme individ, er en afklaring af dubletten, ikke en ændret
   stikprøveafgørelse, og vælter ikke kørslen. En afgørelse uden for dubletmængden giver stadig `failed`.
4. **Rækkefølgen på arket er uden betydning** (`1=3` = `3=1`; arkværktøjet sorterer allerede).
5. **Fravalgt:** at fjerne `1=2`-svaret (et korrekt svar på navnefællen ville igen tælle som afvigelse), at lade
   rækkefølgen bære valget (fejlbart i en tekstfil), et nyt webvalg (sideprojekt) og en regel om »samme udgave«
   (personposter har ingen udgave; reglen ville fastholde udgavelokale dubletter og afgør ikke dubletter inden
   for én udgave).
6. **Prod:** kun DDL (`red_afgoer_source_persona`, `control_run_status`, `relation_binding_state`,
   `red_source_persona_queue`) og webkøens filter; eksisterende afgørelser er uændrede. Deployes efter GO 2's
   `VERIFY_OK` (2026-10-25) i en DDL-ceremoni før 1939; GO 2-pakken er optaget mod de gamle funktioner. Det ene ægteskab fra 2018-20 afgøres separat.
   *Tillæg 2026-10-26:* DDL'en kom i prod med #240 (PR #261). Ægteskabet rettes med `fix_go2_dublet.sql`:
   ægtefællen afgøres igen til familiens post 753 (kandidat nr. 1 i dubletmængden `731=753`), som den nye regel
   ville have valgt; derefter afgøres og bindes ægteskabet til familie 202 (runbook `fix-240-dobbeltfamilier-prod.md`).

## BESLUTTET: #151 — data-ceremonien (GO 2): godkendelsespolitik, 252 bindinger, dubletreglen til rettelse (2026-10-25)

> Plan B2: `docs/superpowers/plans/2026-10-23-trin5ab-overfoersel-b2-ceremoni.md` (Task 5-7). Runbook:
> `docs/runbooks/transfer-5ab-data-prod.md`. Spec: `docs/superpowers/specs/2026-10-21-trin5ab-2018-20-prod-overfoersel-design.md`
> (§3 beslutning 4 og 8, §6.3, §11). Punkt 1 og 5 er projektejerens beslutninger 2026-10-23 og 2026-10-25.

**Baggrund:** Arbejdskørsel 3 (commit `1edb762b`, #257) er pakken, prod genspiller (`PACK_OK`, `pack_sha256`
`46f5d1e5…`; genspilsprøven `REHEARSAL_OK`). Indholdskontrollen mod beviskæden fandt 42 uventede forskelle,
som projektejeren har afgjort.

**Besluttet:**
1. **Godkendelsespolitikken:** runneren godkender selv et overført ark, kun når overførslen giver `aendret=0`,
   hvert bortfald står på arkets egen bortfaldsliste, og arket hverken er kontrolarket eller v3-ægteskabsarket.
   Alt andet venter på projektejeren; en ny linje uden gammelt svar kræver altid et frisk svar. Alle
   overførselsrapporter læses samlet før GO 2 og bindes i GO 2. Udfald: fem ark godkendt af projektejeren
   (kontrol, 2b-i, kø, v2, v3), børnearket automatisk; kontrol-, 2b-i-, kø- og v2-arket er byte-ens med
   arbejdskørsel 2's.
2. **Kandidatkørsel 1 (top-k 3) og dens kontrolkørsel genskabes ikke (H3);** de står som forventede bortfald.
3. **#244 opstod aldrig i prod** (spec beslutning 4). Arbejdskørslen regenererede persona-manifesterne med rigtige
   ægteskabsnumre; prod har aldrig haft de 4 fejlnumre. Rettelsesvejen (`red_ret_aegteskabsnummer`) er deployet,
   men ubrugt, og genbindingen med `supersedes` er ikke øvet i prod. Svaroverførslen sammenligner derfor
   ægteskabsarkenes `S` med den person, svaret bandt i bevisbasen, ikke med et genberegnet gammelt forslag (#257).
4. **Aktørforskellen:** 2a's bevisbase havde en ekstra redaktørprofil, der traf 2a's afgørelser og ikke findes i
   de senere baser. I prod er aktøren prods ene redaktørprofil for alle skridt; det er en forventet forskel, som
   indholdsprojektionen ikke ser.
5. **252 bindinger, ikke 253 (afgørelse A).** Kontrolarket bruger en ny stikprøve og blander kandidaternes
   visningspladser. Spec 5b §23.4's dubletregel binder et svar som `1=3` (to personposter er samme individ) til
   den **laveste visningsplads**. På ét kort stod i beviskæden den personpost øverst, som familien bruger; i
   arbejdskørslen den anden. Ægtefællen bindes derfor til den anden post, og ægteskabet bliver stående som
   forslag uden binding og kildehenvisning, til dubletten slås sammen. Desuden skifter 38 identiteter oprindelse
   mellem kontrolark og familieopslag, fordi stikprøven er ny (19 hver vej; samme personer). Begge dele står som
   forventede forskelle. Fravalgt: at rette reglen før GO 2 (ny DDL-ceremoni og ny arbejdskørsel for ét
   ægteskab) og at ændre det blinde kontrolsvar efter udfaldet.
6. **Dubletreglen rettes før 1939 (åben backlog, DDL):** en dublet skal binde til den bedst rangerede kandidat i
   dubletmængden, uafhængigt af den blandede visningsplads. Det er latent i 2018-20 (ét tilfælde), men 1939 har
   langt flere navnefæller.
7. **Modenhed (spec beslutning 8):** efter `VERIFY_OK` er 5a og 5b's personas, identiteter, bindinger,
   børnehenvisninger, dispositioner, klassifikationer og P-afvisningen for 2018-20 `produktionsverificeret`.
   Oprettelse af nye kanoniske personer (0 i hele kæden) og #244's rettelsesvej forbliver `isoleret
   implementeret`.
8. **Udgavenavne (spec §11):** ingen nye i permanente overflader. Kædefilen er privat, og
   `transfer_5ab_content.sql` tager kilden som argument.

## BESLUTTET: #151 — plan B delt i værktøj (B1) og ceremoni (B2); data-ceremoniens errata (2026-10-22)

> Plan B1: `docs/superpowers/plans/2026-10-22-trin5ab-overfoersel-b1-vaerktoej.md` (to Opus-review-runder, GO med
> rettelser). Spec: `docs/superpowers/specs/2026-10-21-trin5ab-2018-20-prod-overfoersel-design.md` (§6.2, §6.3, §7-§10).
> Punkt 6 er projektejerens beslutning 2026-10-22.

**Baggrund:** Data-ceremonien (GO 2) genspiller beviskæden på en restore af D1 og derefter i prod. Beviskædens
skridt fandtes delvis kun som private scripts, og dens hashes indeholder basens identitet og tilfældige versions-id'er,
så de kan ikke sammenlignes mellem baser.

**Besluttet:**
1. **Plan B deles:** B1 er repo-værktøj med CI-tests; B2 er den private ceremoni (runner, arbejdskørsel, genspilsprøve
   på D1, GO 2). B2's tests kan ikke køre i CI.
2. **Nøglede digests:** hver uuid i en hashet række oversættes via et nøglekort til en nøgle af indholdet; en uuid,
   kortet ikke kender, bliver stående og tælles (`n_uuid_unmapped`), så en forskel aldrig skjules af en pladsholder.
   Base-bundne evidensnøgler (`set_sha256`, `preview_sha256`, `batch_id`, `manifest_sha256` m.fl.) udelades.
3. **Beviskædens private skridt får repo-versioner med test** (profil, afgør, bind, disposition, afvisning,
   kandidater, kontrol, korroboration). Items nøgles i pakken; hashes genberegnes altid i basen.
4. **Errata til spec'en:** autorisationernes manifest-hash sammenlignes kun for `relation_persona` (dispositionernes
   manifest bærer tilfældige versions-id'er); writer-profilen indsættes som sit eget skridt før første writer;
   kontrol af alle skridts tilstand bagefter er ikke mulig, fordi lagene overlapper (`decide` og `reject` skriver begge
   fortolkninger), så runneren klassificerer kun det næste skridt.
5. **Aktøren angives eksplicit** i hvert skridt og skal være en navngiven redaktørprofil; skridtene vælger den aldrig
   selv. Hver afgørelse bærer aktørens navn permanent (D1 har én redaktørprofil, målt 2026-10-22).
6. **Kandidatkørsel 1 (top-k 3) genskabes ikke** (projektejeren); den står som forventet bortfald i §6.3-listen.
   Køens note bærer arkets hash, så en ny kø giver ny note og dermed et nyt v3-ark (forventet kaskade).

## BESLUTTET: #151 — 5a's kalibreringsafgørelser overføres ikke; DDL-ceremoniens errata (2026-10-21)

> **Besluttet af projektejeren 2026-10-21** under planlægningen af overførslen (plan A:
> `docs/superpowers/plans/2026-10-21-trin5ab-overfoersel-a-ddl.md`; spec
> `docs/superpowers/specs/2026-10-21-trin5ab-2018-20-prod-overfoersel-design.md`).

**Baggrund:** 5a ligger ikke i beviskæden. 5b del 1's bevisbase er en kopi af roden, ikke af 5a's base, og
5a's bevisbase blev droppet 2026-10-17. 5a's 31 afgørelser var en blind genbekræftelse af eksisterende
149b-koblinger (24 bekræftet med kandidat 1, 6 sat til uafklaret, 1 via webkøen). De findes kun i en privat
mappe uden for Git, som bevares. De 6 uafklarede berører ingen relationer eller bindinger.

**Besluttet:**
1. **De 31 afgørelser overføres ikke.** Prod beholder alle 587 149b-koblinger. 5a's kode deployes; identitetsvejen
   bevises i prod af 5b's egne afgørelser, der går gennem samme `decide_source_persona_identity`. Kun webkøens
   `web_detail`-spor er ubrugt i prod.
2. **Errata til spec'en** (plan A's tabel): prods DDL-træ er `b42266e` (2026-09-28), ikke `140a17b`; del 1's og 2a's
   bevisbaser er omdøbt tilbage fra karantæne og er input til plan B; dumps er 0600 på krypteret disk som tidligere
   ceremonier; fingeraftryk har en portabel og en prod-lokal del; DDL'en skriver tre promotion-regler og to nye
   felter (tilladt datadelta), så plan B måler »kanonisk delta 0« mod D1, ikke mod rodbasen.
3. **db-verify i rehearsal** køres i en kopi uden de emulerede default privileges: dens egen probe forudsætter lukkede
   defaults, mens prod giver `anon` adgang til nye `public`-funktioner. Vinduet måles i stedet direkte og lukkes af
   migrationernes eksplicitte `REVOKE`; et afbrudt `04` køres igen straks eller fortrydes (runbook §5). Kopien
   beviser ikke lukkethed for funktioner uden for `red_%`; det gør upgrade-testens `anon_exec_public` (finalreview).
4. **Fortrydelsen fjerner DDL-rollens skema-defaults under restoren** og genskaber dem fra preflightens linjer
   (finalreview): ellers åbnede restoren alt i `public` for `anon`/`authenticated`/`service_role` (511 grants), til
   grant-afstemningen lukkede dem. Den lokale del sammenlignes derfor for DDL-rollens skema-defaults mod
   preflighten, ikke mod tilstanden ved fortrydelsens start (et afbrud + genkørsel må ikke bage den tomme tilstand ind).
5. **Fortrydelsen sletter ikke data lydløst** (privat review): ændrer tabellerne sig siden D0 ud over DDL'ens tilladte
   delta, stopper `09` (`UNDO_DATA_LOSS`); projektejeren kan acceptere tabet, bundet til netop det målte deltas hash.
   `09`'s linjefiler er hash-bundne før brug, og en DDL kan ikke køres igen i en pause, hvor den er fortrudt.

## BESLUTTET: #151 — id'er af indholdet; forudsætning for 5a+5b-overførslen (2026-10-21)

> **Besluttet af projektejeren 2026-10-21** i brainstormen og ved godkendelsen af spec'en.
> - Spec: `docs/superpowers/specs/2026-10-21-trin5ab-indholds-id-design.md`.
> - Overordnet: `docs/superpowers/specs/2026-10-21-trin5ab-2018-20-prod-overfoersel-design.md` (§4).

**Besluttet:**
1. **Serveren afleder id'et selv** (tilgang A) med `private.content_uuid(kind, naturlig nøgle)`. Fravalgt: klientleverede id'er i manifestet (B), fordi serveren så skulle stole på klienten, og payloads og signaturer skulle ændres.
2. **8 rækkearter:** ægtefællepersona, omtale, identitetshændelse, kandidatkørsel, kandidat, kontrolkørsel, stikprøve og forældrekort. De øvrige tilfældige id'er bliver og verificeres pr. nøgle i overførslen.
3. **Trækning `-v2`:** stikprøve og kortvisning trækkes efter (input, config, persona_key[, kandidatperson]) i stedet for tilfældige id'er; garantierne i 5b §23.3 er uændrede.
4. **Ark-SQL uden tilfældige id'er:** 2b-i's `O`-linjer slår den gældende afgørelsesversion op ved kørsel.

**Kendt begrænsning (fundet ved implementeringen, accepteret af projektejeren 2026-10-21):** trækningen kan beregnes på forhånd for enhver config, så en redaktør kunne vælge en config med en gunstig stikprøve. Den gamle trækning kunne også fornyes med en ny config, og kontrollen er en advarselslampe mod maskinfejl, ikke et værn mod redaktøren.

**Note til overførslens plan:** klassifikationshændelsers evidensfelt `decision_interpretation_id` føjes til listen over udeladte felter i overførsels-spec'ens §7 (spec §4 pkt. 6). Rettelsen hører til overførslens gren.

## BESLUTTET: #244 — ægteskabsnummeret efter skriverens vindue; 4 numre rettet på ark; afløser pkt. 4's »genafgør« (2026-10-20)

> **Besluttet af projektejeren 2026-10-20** i brainstormen af #244 og ved gennemgangen af spec og ark.
> - Spec: `docs/superpowers/specs/2026-10-20-244-aegteskabsnumre-design.md`.
> - Rapport: `docs/evidensbaseret-genimport/aegteskabsnumre-244-bevis.md`.

**Besluttet:**
1. **Roden rettes i funktionen.** `private.relation_marriage_ordinals` nummererer efter det eneste minimale ordnede ordvindue, som skriveren allerede bruger. Er vinduet ikke entydigt, er positionen NULL som før.
2. **Værn mod bogens eget nummer.** Skriveren afviser en ægtefællepart, hvis bogens »g. N°« modsiger systemets nummer. Udtrækket giver `U nummer_modsiger_bog`.
3. **De 4 skæve numre rettes på et lille hash-bundet ark** (4 linjer, `B`/`U`), ikke med en automatisk regel. Rettelsen er en ny partversion (`origin='ordinal_correction'`) med en rettelsesrække som kilde. Fortolkningen røres ikke, og der skrives ingen nye klassifikationshændelser.
4. **Genbinding via 2b-i-vejen** i samme familie (`supersedes_promotion_id`). Det **afløser** 2026-10-18/20 pkt. 4's »genafgør de 2 ældre bindinger«: intet genafgøres, kun nummeret rettes.
5. **Prod-genspil skal løses udtrykkeligt i overførsels-spec'en.** De autoriserede `relation_persona`-payloads bærer det gamle nummer og afvises med `SPAN_INVALID` af den rettede funktion. Overførsels-spec'en skal vælge mellem ny autorisation af de berørte batches eller genspil med den gamle funktion efterfulgt af rettelse og genbinding, bevise valget i restore og håndtere synlighedshullet mellem rettelse og genbinding.

**Uændret:** restore-only. Familiernes numre (`family_member.ordinal`) røres ikke.

## BESLUTTET: trin 5b 2b-iii — børnehenvisningerne binder flokken til familien; ét ark for alle; drift via reglen (2026-10-20)

> **Besluttet af projektejeren 2026-10-20** i brainstormen af 2b-iii og ved gennemgangen af spec og ark.
> - Spec: `docs/superpowers/specs/2026-10-20-trin5b-2b-iii-boernehenvisninger-design.md`.
> - Rapport: `docs/evidensbaseret-genimport/relationspersonas-5b-2b-iii-bevis.md`.

**Besluttet:**
1. **Målet er kildehenvisning, ikke oprydning.** De 14 `relation.child` er krydshenvisninger til hele børneflokke. Det er et erratum til hovedspecen §22.9, der antog ét barn pr. påstand. Alle børn sad allerede i familien, så 2b-iii skaber ingen nye slægtskaber.
2. **Flokken binder til forælderens familie (tilgang A).** Der oprettes ingen barn-part, og der indføres ingen ny påstandstype.
3. **Reglen `relation-child-v1`** består af krav og afvigelser:
   - **Krav (kan ikke tilsidesættes):** hovedperson og post, én familie med børn, køn, postnumre i forælderens linje, romertal = linje eller kuld, og slægtled.
   - **Afvigelser (kan tilsidesættes af mennesket):** antal, »(?)« og manglende henvisning.

   Køn blokerer.
4. **Ét hash-bundet ark for alle, der opfylder kravene.** Der er ingen særskilt maskinel vej. `U` lader påstanden stå, fordi en afgjort fortolkning ikke kan genåbnes.
5. **Drift håndteres via reglen, ikke via et øjebliksbillede.** Bindingen genberegner kravene mod familien, som den ser ud nu. En ændring, der stadig passer med bogen, kan genbindes uden ny afgørelse.

**Uændret:** restore-only. Én påstand bundet til flere familier er udskudt.

## BESLUTTET: `mention.place` udsættes; aldersregel v2 designet, men ubrugt; strammere partnertræf i navneregel v3; falske ordinal-afvigelser bindes og noteres (2026-10-18/20)

> **Besluttet af projektejeren.**
> - **18/10:** i brainstormen af 2b-ii runde 2 (spec §17.3).
> - **20/10:** valget om ordinal-afvigelserne efter rundens slutreview.
>
> Rapport: `docs/evidensbaseret-genimport/relationspersonas-5b-navneregel-v3-bevis.md`.

**Besluttet:**
1. **`mention.place` udsættes.** 246 klausuler (spec §17.3) stod i `afventer_identitet`, fordi et sted-aktørforslag mangler en persona. Ingen af rundens 12 ægteskaber afhang af det. Det tages op sammen med stedsentiteterne, ikke i 2b-ii.
2. **Aldersregel v2 er designet, men ikke brugt.** Den udelader årstal inde i en DAA-henvisning. Ingen af de 12 havde nul partnertræf og et årstal efter »DAA«, der ville have vendt sagen. Derfor er `aarstal-120-v1` og `red_afgoer_source_persona` uændrede.
3. **Partnertræf i navneregel v3 (slutreviewets fund F2; indført af sessionen efter slutreviewet, projektejeren bekræfter ved merge).**
   - **`S`** kræver efternavnet plus mindst ét fælles kerneord mere. Efternavnet alene giver ikke `S`.
   - **`D`/`N` og P-linjen** kræver 0 *løse* træf. Et løst træf er v2's halvdelsregel eller blot ét fælles kerneord. Ved en `navn:`-rettelse gælder kravet både regelens navn og det rettede navn.

   Det løse værn er bevidst groft. Det skal fange en mulig dublet, før en ny person oprettes. Prisen er flere `U`, og dem afgør et menneske.
4. **Falske ordinal-afvigelser bindes og noteres** (2026-10-20). Når en påstands tekst rækker ud over klausulen, nummererer `private.relation_marriage_ordinals` forkert. Det gælder 2 poster og 4 påstande i 2018-20.
   - De 2 ægteskaber i runde 2 er bundet trods fejlen, fordi partneren er rigtig og bekræftet.
   - Alle 4 falske `ordinal_afvigelse` skal besvares »behold familiens nummer«.
   - Rodfejlen rettes i en separat runde, der også genafgør de 2 ældre bindinger.

   > Rettet 2026-10-20 (#244): årsagen er en parentes midt i klausulen, ikke en overskreden klausulgrænse; se aegteskabsnumre-244-bevis.md. »Genafgør« er afløst af rettelse og genbinding (se #244-posten øverst).

**Uændret:** restore-only. P-linjens forkerte ægteskabsfortolkning er afvist med `red_decide_interpretation` i bevisbasen (2026-10-20).

## BESLUTTET: trin 5b 2b-ii — nye personer kun som afdøde efter aldersregel; disposition pr. aktør; børnene til 2b-iii (2026-10-17)

> **Besluttet af projektejeren 2026-10-17** i brainstormen af 2b-ii, efter råd fra en uafhængig rådgiver (fable)
> om synlighed. Spec: `docs/superpowers/specs/2026-10-17-trin5b-2b-ii-nye-personer-og-disposition-design.md`.
> Bygger på posten 2026-10-12 nedenfor.

**Besluttet:**
1. **Omfang:** 2b-ii = `family.id` som identity, vejen til nye personer (`relation_person_create`), de 14
   ægteskaber uden ægtefælle-persona (deterministisk andet gennemløb og et privat ark; ingen model læser
   teksten) og klausul-dispositionen. De 14 børnepåstande flyttes til en egen skive, **2b-iii**.
2. **Nye personer oprettes kun som afdøde.** Arkets token `D` kræver, at alle årstal i klausulen er ≤ 1906
   (2026 − 120; skærpet samme dag fra »gift senest 1921«, fordi hvert årstal kan være et fødselsår, spec errata §15.5):
   ægtefællen er da mindst 120 år, samme grænse som feedets nødbremse. Projektejeren bekræfter hver linje. Det giver
   `levende = false` med grundlaget i kvitteringen. En ny person, der ikke kan erklæres afdød (`N`), oprettes
   ikke. Den venter, til ægtefællens dødsforslag kan knyttes til personaen. **Det ændrer posten 2026-10-06
   pkt. 3** (»`levende = true`, indtil dødsfakta afgøres af et menneske«). Grunden: en levende ny person ville
   være skjult, og den ville også skjule hele sin familie for læserne (`family_offentlig`).
3. **Klausul-disposition pr. aktør.** En klausul går fra `afventer_identitet` til `fortolkning_foreslaaet`,
   når hver aktør ud over hovedpersonen har en persona med afgjort identitet. Om forslagene er afgjort, er
   uden betydning. Aktørforslag uden persona blokerer. Det erstatter hovedspecens krav om, at alle citerende
   påstande skal være afgjort, som kun ville have frigjort 16 af 390.

**Uændret:** restore-only. Nye personer er `staged`, indtil prod-overførslen aktiverer dem.

## BESLUTTET: trin 5b 2b deles i 2b-i og 2b-ii; genbinding som ny binding ved siden af den gamle; review-fund afvejes mod opgaven (2026-10-12)

> **Besluttet af projektejeren 2026-10-11/12** i brainstormen af 2b og efter spec-reviewet. Spec:
> `docs/superpowers/specs/2026-10-11-trin5b-2b-i-genbinding-og-aegtefaeller-design.md`. Bygger på posten
> 2026-10-11 nedenfor.

**Besluttet:**
1. **2b deles:** 2b-i = genbinding efter rettelse, de 3 ordinal-afvigelser og de 31 uafgjorte ægtefæller
   (22 i et undtagelsesark, 9 i webkøen med partnerkontekst); 2b-ii = nye personer og klausul-dispositionen.
2. **Genbinding er en ny binding ved siden af den gamle** (append-only), unik pr. fortolkning og tilstand;
   ingen genbinding, hvis strukturen er flyttet til en anden familie. Tabellens generelle unikhedsregel bliver
   partiel for ikke-familiemål.
3. **Arket følger del 1's mekanik** (udtræk + psql-script i én transaktion): ingen nye RPC'er eller tabeller.
   `F` (behold familiens nummer) skrives som klassifikationshændelsen `ordinal_beholdt`.
4. **Review-fund afvejes mod opgaven.** Fire Codex-runder voksede spec'en fra ca. 290 til 539 linjer; Opus
   afvejede fundene (nødvendig / forenkl / kendt begrænsning / afvis), og otte teoretiske risici ved denne
   skala står som kendte begrænsninger, som overførsels-spec'en skal tage stilling til før prod.

**Uændret:** restore-only fortrydelse; prod først efter 5a's ceremoni og gennem en overførsels-spec.

## BESLUTTET: trin 5b del 2 i tre skiver; 2a binder det afgjorte og viser kilden for læseren (2026-10-11)

> **Besluttet af projektejeren 2026-10-11** i brainstormen af del 2. Spec:
> `docs/superpowers/specs/2026-10-11-trin5b-2a-binding-design.md`. Bygger på posterne 2026-10-06 og
> 2026-10-10 nedenfor.

**Baggrund.** Del 2 rummer fire forskellige slags arbejde: binding af det afgjorte, menneskelig
behandling af uoverensstemmelser og nye personer, børn med eget kortdesign samt to særsager. Samlet ville
det blive én stor spec og én stor plan, og læseren ville først se noget, når det hele var færdigt.

**Besluttet:**
1. **Del 2 skæres i tre skiver:** 2a binder de 203 ægteskaber med afgjorte parter og de 7 accepterede
   forældre; 2b tager de uafklarede (31 uoverensstemmelser, nye personer, »(F.: …)«-fejllæsningen, klausul-dispositionen, M1-M3
   og M5-M10); 2c tager børnene.
2. **Læseren skal se kilden.** 2a tilføjer en offentlig læsefunktion `public_family_sources`, så web viser
   »Kilde: DAA 2018-20 · ‹post›« ved et ægteskab og en forældrelinje. Kilden tages fra bindingen og den
   publicerede post, ikke fra loaderens vielse-citation (som mangler side og ikke findes for 24 familier).
3. **Bind trods ordinal-afvigelse.** Afviger bogens ægteskabsnummer fra familiens, men har hovedpersonen
   kun én familie, bindes ægteskabet og klassificeres `ordinal_afvigelse` til 2b (3 påstande, hver hos en hovedperson med kun én familie).
   Identitetskernen gør det samme (final review M9).
4. **Forældrene bindes i 2a,** fordi de allerede er afgjort af projektejeren i del 1.

**Parkeret** (kræver hver sin beslutning): familiekorrektion for `F`-kortet og `samme_som` for dubletten.
**Uændret:** restore-only fortrydelse; prod først efter 5a's ceremoni og gennem en overførsels-spec.

## BESLUTTET: trin 5b — menneskets kontrol omdesignet til korte, besvarlige kort; børn og uoverensstemmelser til del 2 (2026-10-10)

> **Besluttet af projektejeren 2026-10-10** efter design-review (Claude + Codex `gpt-5.6-sol`) af det
> første kontrolark og et Opus-review af spec-teksten. Spec: `docs/superpowers/specs/2026-10-06-trin5b-relationspersonas-design.md` §22.9
> og §23. Ændrer betydningen af punkt 2 i posten fra 2026-10-06 nedenfor.

**Baggrund.** Det første kontrolark (63 linjer) kunne ikke besvares: det viste hverken hvem
hovedpersonen er, hvad bogen skriver, eller forældrelinjens anden forælder, og alle linjer skulle udfyldes,
også uoverensstemmelser uden for målingen. For børn pegede »familievalget« på flere børn i samme familie.
Et »bestået« kunne dermed bygge på gæt og autorisere 181 maskinelle afgørelser.

**Besluttet:**
1. **Børn (`relation.child`) tages ud af del 1** og får deres eget design i del 2 (kandidaten er barnet).
2. **Arket rummer kun de kort, der skal afgøres:** blinde ægtefællekort (alle navnefæller + `K`
   tilfældige) med hovedperson, bogens ordrette sætning og kandidaternes leveår, titler, forældre og egen
   post — men uden score eller maskinens svar — og forældrekort som udsagn (A/R/F/U). Tidsmæssigt umulige
   kandidater vises ikke; er rang 1 selv umulig, udelukkes personaen fra den maskinelle bekræftelse.
3. **Ægtefællekontrollen er en advarselslampe, ikke en statistisk validering.** 0 afvigelser tillader
   maskinel bekræftelse; én afvigelse stopper den, og en ny kontrolkørsel kræver en dokumenteret
   årsagsrettelse. Rapporten angiver den øvre fejlgrænse, beregnet alene af de tilfældige kort.
4. **Forældrene afgøres af mennesket** og hverken autoriserer eller blokerer ægtefællernes identitet;
   `F` (familien i basen passer ikke) og `U` skriver intet og går til del 2.
5. **Uoverensstemmelserne (31) og forældren uden kandidat behandles i del 2**, prioriteret: først de 9, der
   kan pege på fejl i databasen. En rettelse af en kanonisk familie kræver sit eget workflow og en ny beslutning.
6. **Dubletter på et kort besvares `1=2`** (tilføjet samme dag under udfyldningen). Står samme individ to
   gange i basen, nævner mennesket begge pladser; kortet er enigt med maskinen, hvis maskinens kandidat er
   blandt dem, og dubletten gemmes til del 2's `samme_som`-arbejde (spec §23.4).

**Uændret:** forseglingen og hashbindingen; ingen fulde afgørelsesark. `family_corroboration`-kernen får
én ekstra afvisning (udelukket persona). Ægteskaber afgøres maskinelt i del 2 uden kontrolkørsel som
betingelse, når begge identiteter er afgjort.

**Erratum 2026-10-21 (#151, indholds-id):** stikprøven trækkes efter `sha256('control-sample-v2:' ‖ input_sha256 ‖ ':' ‖
config_sha256 ‖ ':' ‖ persona_key)` og kortene vises efter `…'control-display-v2:'… ‖ candidate_person_id` i stedet
for kørsels- og persona-id'er, så trækningen kan genspilles i prod; garantierne er uændrede (indholds-id-spec §3).

## BESLUTTET: trin 5b — familie-forankret maskinel identitet (`family_corroboration`) ændrer 5a §4.2 (2026-10-06)

> **Besluttet af projektejeren 2026-10-06** ved godkendelsen af 5b-specen
> (`docs/superpowers/specs/2026-10-06-trin5b-relationspersonas-design.md`) efter brainstorm og syv
> review-runder (Claude + Codex).

**Baggrund.** 5a §4.2 lukkede enhver identitetsskrivning ud fra lighed: kun menneskelige afgørelser,
oprettelse med kvittering, 149b's faste 1:1-kobling og reversal. 5b skal give de cirka 248
ægtefæller i 2018-20 en identitet, og et fuldt menneskeark strider mod beslutningen om ingen flere
fulde afgørelsesark (2026-09-27).

**Besluttet:**
1. **Ny smal kerne-oprindelse `family_corroboration`.** Den må kun acceptere en ægtefælle-persona
   som den eneste partner i hovedpersonens familie med det matchende ordenstal. Kernen efterprøver
   selv proveniens, struktur, kandidat og familiekontekst under rækkelåse (spec §6.2). Alle andre
   lighedsmatch forbliver lukkede.
2. **Maskinen må kun skrive efter en bestået kontrolkørsel:** serveren vælger en blind stikprøve,
   projektejeren afgør den i et forseglet ark, og én afvigelse stopper al maskinel bekræftelse
   (spec §7).
3. **Ny oprindelse `relation_person_create`** til nye personer efter et menneskeligt `N`. Nye
   personer oprettes `staged` og med `levende = true`, indtil dødsfakta afgøres af et menneske.
4. **Relationer bindes strukturelt til familien** med en ny regeltype `structural_family` ved siden af
   trin 4's tekstbinding.
5. **Fortrydelse sker kun ved restore**, som for 4.1c og 4.4. Rettelser i drift sker fremad via
   menneskelige afgørelser.

**Uændret:** ingen automatisk accept uden for disse to oprindelser; prod kræver en separat
overførsels-spec og GO; 5a deployes først for sig.

## BESLUTTET: roadmap-trin 4 afsluttet for 2018-20 — trin 5 aktiveret, 5a først (2026-10-05)

> **Besluttet af projektejeren 2026-10-05** efter prod-overførslen af 2018-20's fortolkningskæde
> (`VERIFY_OK`, changelog 2026-10-05).

**Baggrund.** Trin 4's færdigbevis (trin 4-spec §2 punkt 5 og §8.5) var kæden `klausul →
forslag → afgørelse → binding` `integreret ende-til-ende` i én restore for 2018-20,
hovedpersonens persona. Det blev nået med 4.5 (2026-09-26), gentaget for hele 2018-20
(2026-10-03) og er nu kørt i prod (2026-10-05): 3.739 forslag, 676 afgørelser og 622 bindinger
med pakkens tre digests. Ingest og afgørelse er `produktionsverificeret` for 2018-20; promotion
kun for bindingsdelen. Det er mere, end trin 4 krævede.

**Besluttet:**
1. **Trin 4 er afsluttet for 2018-20.** 1939's kæde hører til trin 6 (trin 4-spec §11.4).
   Issues lukkes: #147 og #148 (leveret); #195 (klausul-projektionen, merget i #197 og brugt til
   afstemningen af 4.1c i prod); #196 som **erstattet** — projektionen er merget (#212/#214), men
   dens DDL blev aldrig deployet, og overførslen verificerer i stedet med tre nøglede digests
   (overførsels-spec 2026-10-03 §3.2, beslutning 7).
2. **Trin 5 er aktiveret** i rækkefølgen fra brainstormen 2026-09-24: **5a** én identitetsvej
   (#151) → **5b** personas for ægtefæller og børn samt oprettelse af nye kanoniske personer
   (trin 4-spec §11.3/§11.7) → **5c** slægt, linje og generation som placement/membership (#150).
   Hver del får sin egen spec og plan.
3. **5a starter med en genbekræftelse, ikke med Task 0.** Spec og plan (2026-09-24, gren
   `docs/151-identitetsvej`, ikke pushet) er skrevet før 4.5, kontrolmodellen, omsegmenteringen og
   overførslen kom på `main`. De holdes op mod den nuværende kode og skema, og afvigelser rettes
   i planen, før udførelsen begynder. Planens to forudsætninger — 4.5 merget og trin 5 aktiveret
   — er hermed opfyldt.
4. **Restpunkter fra trin 4 er egne opgaver, ikke forudsætninger for trin 5:**
   - næste promptversion med »var † [dato], da …«-reglen og titel/gods-reglen (2026-10-03).
     Kontraktfrysen (2026-10-01) gjaldt til den fulde kørsel og er dermed ophørt; selve
     promptversionen kræver sin egen GO, og dens nye fortolkninger erstatter de 13 `U`-kort;
   - oprydning af de 138 navne-assertions med titelord;
   - runnerens håndtering af Codex' nye kvotefejl.

**Uændret:** prod-mutationer kræver fortsat en udtrykkelig GO pr. apply, og roadmappens
rækkefølge (trin 5 → 6 → 7) står.

## BESLUTTET: titler og »til <gods>« er ikke en del af navnet — heller ikke i fortolkningsforslag (2026-10-03)

> **Besluttet af projektejeren 2026-10-03** under kontrolarket for den fulde 2018-20-kørsel (#147).
> Skærper navne/titel-princippet fra 2026-06-15 (titel ≠ navn) og udvider det til godsbetegnelser
> og til `person.name`-forslag fra fortolkningskæden.

**Udløser.** Af de 22 `person.name`-uoverensstemmelser (`REAL_DIFF`) i kontrolarket har 12 en titel
i værdien (»greve«, »komtesse«, »friherreinde«) og én en godsbetegnelse (III-15: »til
<gods>«). Prompten siger ikke, at titler og godser holdes ude af navnet. Ingen af de 241
`MATCH`-navne har titelord. Databasen selv har 138 navne-assertions med titelord fra tidligere
indlæsninger.

**Besluttet:**
1. **Titler er aldrig en del af `person.name`.** De er `person.title`/`titel`-fakta; visningen
   komponerer navn + titel. Undtagelse, der skal formuleres i navneregelen: tyske grene efter 1919,
   hvor titlen juridisk er en del af efternavnet.
2. **»Til <gods>« er aldrig en del af navnet.** Det er et ejerskab: `person.estate` → relation
   person →[ejer, periode]→ gods-entiteten. Ejerskab skifter over livet og mellem udgaver; i
   navnet ville det give falske navnevarianter, ødelægge navnematchningen og tabe perioden.
3. **Identifikation sker i trin 5, ikke i navnefeltet.** At »til <gods>« skiller navnefæller
   ad, er et ægte behov — men som identitetssignal (ejerskabsfakta, placering, løbenummer) i
   identitetsafstemningen, ikke bagt ind i en navnestreng. Det ordrette navn bevares i klausul og
   narrativ og kan altid gengives.

**Afvejet og forkastet:** at forslaget gengiver kilden ordret. Et forslag skal være kildetro
*inden for sit prædikat*; et dødsforslag tager heller ikke resten af sætningen med.

**Konsekvens nu:** de 13 kort afgøres `U` (»titel i navn« / »godsbetegnelse i navn«) og er
ubundne. `unresolved` er en endestation for RPC'en (`red_decide_interpretation` afgør kun
`proposed`), så de genåbnes ikke: vejen frem er nye fortolkninger fra næste promptversion, der
erstatter dem. Kontraktfrysen (2026-10-01) står ved magt: regelen i prompten venter på næste
promptversion, sammen med »var †«-reglen. III-15's ejerskab findes kun i
navneforslaget (intet `person.estate`-forslag, intet faktum) — et overset udsagn, ikke et tab:
narrativet bærer det.

**Åbent:** oprydning af de 138 navne-assertions med titelord i databasen er sin egen opgave.

## BESLUTTET: 2018-20 fortsætter med `gpt-5.6-terra` — Sonnet er målt og noteret som kandidat (2026-10-02)

> **Besluttet af projektejeren 2026-10-02.** Kontraktfrysen i beslutningen 2026-10-01 står ved
> magt. Projektejeren gav samme dag tilladelse til, at Anthropic måtte modtage pilotens 34 poster,
> **kun** til en måling via Claude-abonnementet. Det ændrer ikke behandlingsgrundlaget fra 2026-09-06
> for kæden.

**Målingen** (spike, kun tal; script og svar privat i `~/.private/model-maaling/`). Samme prompt
(`d46cda80…`), samme claims-skema og samme validering (`partition_record_claims`) som terra. Kaldet
`claude -p --model claude-sonnet-5 --tools ""` med fast output-skema, uden MCP, indstillinger eller
sessionslog: 0 værktøjskald, 0 subagenter.

| Pilotens 34 poster | terra | Sonnet |
| --- | ---: | ---: |
| Gyldige claims | 233 | 427 |
| Afvist af valideringen | 16 (6 %) | 48 (10 %), heraf 29 prædikater uden for ordforrådet |
| Præcision mod projektejerens domme | 165/165 | 142/143 |
| Claims uden dom | 68 | 284 |
| `mention.place` / `mention.person` | 26 / 0 | 120 / 59 |
| Input-tokens | 597.000 | 355.000 (150.000 fra cache) |
| Output-tokens | 23.000 | 200.000 (137.000 tænkning) |
| Tid pr. post | ≈ 20 s | ≈ 70 s |

**Vurdering.** Præcisionen er reelt ens, hvor der findes en dom. Sonnets ekstra mængde er især
omtaler, som ikke kan promoveres og forbliver `proposed` (beslutningen 2026-09-27), så de giver ingen
læserværdi i dag. Output-forbruget er 8½ gange terras. Målingen kan ikke afgøre, om Sonnets udømte
claims er sande, eller om terra overser fakta: matchet er ordret på værditekst, og dommene blev
afgivet på terras formuleringer, hvilket favoriserer terra.

**Besluttet:**
1. 2018-20 fortsætter med terra. Kørslen over de 488 poster er færdig under manifest `f5a76e1b…`.
2. Sonnet er kandidat til omtaler af personer og steder (trin 5) og til næste årbog. Et skift kræver en
   ny beslutning og en spec for en Claude-backend: værktøjer slået fra, sandbox, ny kontraktversion og
   behandlingsgrundlag for hele kæden. Det kræver også en måling af Sonnets udømte claims på et blindt
   ark.

## BESLUTTET: ingen særskilt prod-overførsel af piloten — hele 2018-20 køres i restoren og overføres samlet (2026-10-01)

> **Besluttet af projektejeren 2026-10-01**, inkl. underpunkt 1 og 2. Ændrer skridt 5 i
> beslutningen 2026-09-27 om omsegmentering (»derefter 4.4+4.5 i prod«) og afløser parkeringen
> 2026-09-23: 4.4+4.5 får ikke deres egen prod-GO. Kontrolmodellen (2026-09-27) gælder uændret.

**Baggrund.** Piloten er kørt om på de omsegmenterede klausuler (`genbind-44-pilot-2018-20.md`):
34 poster, 230 forslag, 46 bindinger, 24 kort. Den særskilte prod-vej (spec 2026-09-24 på
`docs/147-pilot-prod-vej`) blev designet til at redde 243 afgørelser, der havde taget dage; nu er
det 24 kort fra én session. En særskilt overførsel af 32 poster ville koste en fuld prod-ceremoni
(spec, plan, review, rehearsal, GO) for data, ingen læser ser (beslutningen 2026-09-27: 4.4 giver
ingen læserværdi i sig selv).

**Besluttet:**
1. **Pilotens egen overførsel springes over.** Alle 488 `eligible` poster i 2018-20 køres gennem
   kæden i en restore af et frisk prod-dump: modelkald, ingest, kontrolmodel, binding. Derefter
   overføres resultatet til prod **én gang**. Prod får præcis restorens forslag og afgørelser via
   den nøglede pakke (afsnit 1 i 24/9-spec'en: `interpretation_key`, `decision_fingerprint`,
   `pack_sha256`), aldrig et nyt modelkald mod prod. 4.4's gamle GO-pakke (#196) genbindes ikke;
   den afløses af overførslens egen spec og GO.
2. **Pilotens arbejde går ikke tabt.** Runnerens cache-identitet er profil, model, `prompt_sha256`,
   `record_key`, postens input-hash, `clause_set_sha256`, claims-skema og kontraktversion — ikke
   manifest eller bundt. De 34 pilotposter kommer derfor tilbage fra cachen, forslagene bliver
   identiske, `interpretation_key` ligeså, og de 24 afgørelser kan forudfylde kortene. Det holder
   kun, hvis restorens kildetekst og klausulsæt er som i dump `ddbe94b8…`, og intet i
   cache-identiteten ændres (underpunkt 1).

**Underpunkter:**
1. **Kontrakten fryses til den fulde kørsel:** ingen ny prompt-, profil- eller kontraktversion før
   den er kørt. Promptreglen for »var † [dato], da …« venter derfor. En ændring ville ændre
   `prompt_sha256`, så alle 488 poster — også pilotens — sendes til modellen igen, og
   pilotafgørelserne skal tages om.
2. **Omsegmenteringens fortrydelsesvindue lukker ved den samlede overførsels GO** (ikke ved en
   pilot-GO, som tidligere planlagt). Prisen er, at `~/.private/omseg-prod/` bevares til da.
   Projektejeren kan lukke vinduet tidligere; intet i prod afhænger af de gamle klausuler.

**Skøn** (skaleret fra piloten, 34 → 488 poster; piloten har længere poster end gennemsnittet,
så tallene er snarere for høje end for lave):

| | Skøn | Grundlag |
| --- | ---: | --- |
| Nye modelkald | 454 poster | 488 − 34 i cachen |
| Input-tokens | ≈ 8,0 mio. | 597.185 / 34 pr. post |
| Forslag i alt | ≈ 3.300 | 230 / 34 |
| Bindinger (`MATCH`) | ≈ 660 | 46 / 34 |
| Uoverensstemmelser (`REAL_DIFF`) | ≈ 57 | 4 / 34 |
| Forbliver `proposed` | ≈ 2.600 | ikke-promoverbare + `SKRIVEMAADE` + `NO_FACT` |

**Kortantal afhænger af, hvad der er »én kørsel«.** Kontrolmodellen trækker 20 stikprøvekort pr.
kørsel og stopper hele kørslen ved én fejl. Som én kørsel: ≈ 57 + 20 ≈ 77 kort, tre ark à højst
30. Flere kørsler koster 20 kort ekstra hver, men et stop rammer mindre. Opdelingen afgøres i
planen.

**Konsekvens for prod:** 4.4's oprindelige præmis var, at prod har 0 fortolkninger. Overførslen
giver prod ≈ 3.300 fortolkninger, heraf ≈ 660 bundne. Restoren tages af et frisk dump. Drift
mellem restore og prod ved overførslen — redaktionelle rettelser, ændrede klausuler — er
overførsels-spec'ens opgave (`decision_fingerprint`, `CLAUSE_SET_DRIFT` fra 24/9-designet).

**Rækkefølge:** (a) plan for den fulde kørsel i restoren (pilotplanens Task 1-3 i stor skala;
manifest over 488 poster kræver GO på hashes før modelkald); (b) spec for den samlede overførsel
med pakken som kerne. (b) kan skrives, mens (a) kører.

## BESLUTTET: GO til profil `daa-2018-20-v2` — regler `clause-rules-2018-20-v3` (2026-09-27)

> **Besluttet af projektejeren 2026-09-27**, jf. profilens `requires_human_go_for_change`. Skridt 2
> i beslutningen nedenfor (omsegmentering før 4.4).

**Indhold** (additivt; `daa-2018-20-v1` står uændret, så 4.1c's prod-klausuler kan reproduceres
591/591):
- `section_numeral_pattern` `^[IVX]{1,4}\.$` (#189): et fritstående romertal mellem to
  sætningstegn klipper ikke sætningen; klausulen bliver længere og flages `section_numeral`.
- `abbreviation_match` = `case_insensitive` (review 35, P3): forkortelseslisten slås op uden
  hensyn til store/små bogstaver.
- `Sr.`, `Pol.`, `Jahrg.` tilføjet listen (204 → 207).

**Virkning på 2018-20** (målt mod prod-teksterne, kun tal): 868 → 787 klausuler, 42 poster
ændret, klausuler under 8 tegn 26 → 2. En generel regel for korte versal-ord er fravalgt, fordi
106 af 153 ramte ord også står uden punktum i bogen.

**Afgrænsning:** GO'et gælder profilen. Prod ændres først af writer-operationen (skridt 4), der
får sin egen spec, rehearsal og GO.

## BESLUTTET: 2018-20's klausuler segmenteres om FØR 4.4 kører i prod — med en ny writer-operation, ikke restore (2026-09-27)

> **Besluttet af projektejeren 2026-09-27** på grundlag af en måling samme dag. Afgør review 35's
> P3/P4/S4 (§3.1, anbefaling 1). Ændrer rækkefølgen i beslutningen 2026-09-23 (4.4 parkeret):
> 4.4+4.5's prod-kørsel venter nu også på omsegmenteringen.

**Målingen** (kun tal; scripts og detaljer privat i `~/.private/p3-maaling/`). Den nuværende
segmenter genskaber prod-klausulerne fra 4.1c eksakt (591/591 ledger-hashes).

| | Prod | #189 (romertal) | #189 + kendte forkortelser |
| --- | ---: | ---: | ---: |
| Klausuler | 868 | 819 | 787 |
| Klausuler < 8 tegn | 26 | 5 | 2 |
| Poster ændret (af 101 med mere end én klausul) | — | 25 | 42 |
| Pilotposter ændret (af 32) | — | 7 | 8 |
| Pilotforslag / bindinger, hvis citerede klausul erstattes | — | 57 / 13 | 57 / 13 |

490 af 591 poster har kun én klausul og kan ikke rammes. Pilotens to kendte fejl (I-7, I-11)
ligger begge blandt de 25 romertals-poster. Ingen binding bliver usand; dens citat peger på en
klausul, der erstattes. Review 35's forslag om at spærre split efter ethvert kort versal-ord er
**forkert**: 106 af 153 ramte steder er ord, der også står uden punktum i bogen. Den sikre
rettelse er profilens egen forkortelsesliste slået op uden hensyn til store/små bogstaver, plus
`Sr.`, `Pol.`, `Jahrg.`.

**Hvorfor ikke restore (valg a):** restoren fra 18/9 ville rulle anon-hærdningen og
medie-indkapslingen (#204/#206), bogmærker og redaktionelle rettelser tilbage, og øvelsen
2026-09-17 viste, at en restore ikke er trofast. **Hvorfor før 4.4:** prod har i dag 0
fortolkninger, så en omsegmentering har intet, der afhænger af de gamle klausuler. Efter 4.4
skulle operationen også håndtere forslag, der citerer dem (S4). 4.4 giver ingen læserværdi i sig
selv, så ventetiden koster kun tid.

**Rækkefølge:**
1. **P4** — klausulsættet i runnerens cache-nøgle (kontrakt `evidence-runner-1.2`) og en
   `segmenter_version`, der afledes af koden. Kræver ingen afgørelse; gennemført 2026-09-27.
2. **Segmenteren** — #189 (romertal) + forkortelsesopslaget ovenfor som ny profil- og
   regelversion. Profilændringer kræver projektejerens GO (`requires_human_go_for_change`).
3. **S4** — en ny forslags-kørsel for en post med åbne forslag skal afvises fail-closed eller
   erstatte med en menneskelig superseded-beslutning (spec'ens krav), før piloten køres om.
4. **Writer-operationen** — omsegmentering af en post uden afhængige fortolkninger: spec, plan,
   rehearsal i en restore. Prod-DDL ⇒ review-budget efter beslutningen 2026-09-23.
5. **Piloten om** og kontrolmodellen på de nye forslag; derefter 4.4+4.5 i prod. Pilotens cache
   er skrevet under kontrakt 1.0 og genbruges ikke af en 1.2-runner, så alle 32 poster sendes
   igen; fra 1.2 rammer en senere omsegmentering kun de ændrede posters cache.

**Pilotens tal** (4.5-rapporten, kontrolmodel-kørslen) er målt på den defekte segmentering og
står med det forbehold.

## BESLUTTET: mennesket ser kun uoverensstemmelser og en stikprøve — ingen fulde afgørelsesark (2026-09-27)

> **Besluttet af projektejeren 2026-09-27** (forslag 2026-09-26), punkt 1-5 og stikprøve på
> 20. Ændrer spec 2026-09-06 §8.2 (»afgørelsen
> bruger projektets menneske-ark«) og berører åbent punkt 11.2.

**Baggrund (4.5-pilotrapporten, `interpretation-pilot-2018-20.md`).** Projektejeren afgjorde
et ark på 243 linjer for 32 poster. Det krævede flere arbejdssessioner over flere dage, og
projektejeren har meddelt, at flere fulde ark ikke er en farbar vej. Samtidig viste arket:

- **0 afvisninger blandt 159 nye forslag** (rettet 2026-09-27: 1 fejl fundet ved genlæsning, præcision
  241/243 — se `kontrolmodel-koersel-2018-20.md`). Præcision 242/243; den ene afvisning var et claim,
  4.3b allerede havde dømt usandt.
- **71 % af forslagene kan ikke føre nogen vegne.** Kun 70 af 243 har et promoverbart prædikat.
- **En binding ændrer intet kanonisk.** Den kobler en kildehenvisning til et faktum, der allerede
  findes (spec §8.3). En forkert binding er en forkert kildehenvisning, der kan fortrydes — ikke
  forkerte data.
- **Kun 5 af 70 er reelle uoverensstemmelser** med databasen; 43 matcher, 16 er skrivemåde, 6
  mangler et kanonisk faktum.
- **Pilotens eneste fejl ville være fanget af punkt 3 nedenfor:** det afviste dødsclaim matcher
  ikke personens eksisterende dødsfaktum og ville være vist som uoverensstemmelse.

Med den nuværende model kræver resten af 2018-20 ≈ 3.450 afgørelser (≈ 14 ark). Menneskets tid
er kædens flaskehals, ikke model, pris eller kode.

**Besluttet:**
1. **Ingen fulde afgørelsesark.** Forslag med ikke-promoverbare prædikater afgøres ikke; de
   forbliver `proposed`. Intet går tabt — de kan afgøres senere, hvis et læser-udløb (fx en
   fakta-sektion med kilde pr. faktum) gør dem værdifulde.
2. **Maskinel accept, når to læsninger er enige.** En promoverbar fortolkning, hvis værdi matcher
   en eksisterende assertion under RPC'ens egen normalisering (`MATCH`), accepteres og bindes
   maskinelt: `red_decide_interpretation` med `decision_evidence.method =
   'machine-corroboration-v1'`, kørt under projektejerens redaktionsprofil med henvisning til
   denne beslutning. Metodefeltet skiller maskinelle fra menneskelige afgørelser, så de kan
   tælles, efterprøves og fortrydes for sig. Ingen DDL. Forbehold: databasens værdi stammer fra en tidligere
   udtrækning af samme bog, så enigheden er to uafhængige *læsninger* af samme tekst, ikke to
   kilder. En fejl, begge læsninger deler, fanges kun af stikprøven (punkt 4).
3. **Mennesket ser kun uoverensstemmelserne:** promoverbare fortolkninger, hvor værdien er
   reelt forskellig fra databasens (i piloten 5 af 243). Skrivemåde-forskelle sorteres maskinelt
   fra først og tælles; de forbliver `proposed`, indtil en normaliseringsregel er besluttet.
4. **Stikprøve som kvalitetskontrol:** 20 tilfældige, maskinelt accepterede forslag pr. kørsel
   (fast seed, trukket før kørslen). Findes én fejl, stopper kørslen, og årsagen afklares før
   næste. Ved pilotens fejlrate (1 af 243) udløser stikprøven et stop i ca. 8 % af kørslerne.
5. **Kortformat:** et ark er højst ca. 30 kort, så det kan afgøres i én arbejdssession.

**Konsekvens for pilotens tal:** i stedet for 243 kort ville projektejeren have set ≈ 25 (5
uoverensstemmelser + 20 i stikprøven). For resten af 2018-20: ≈ 70 uoverensstemmelser plus én
stikprøve pr. kørsel, frem for ≈ 3.450.

**Hvad det koster:** et lille script (maskinel accept + stikprøvetræk) og en errata til spec
§8.2. Kræver en variant af målfindingen (`interpretation_promotion_targets.sql` ser i dag kun på
`accepted`; matchet skal beregnes over `proposed`, før noget accepteres). Genbruger
`red_decide_interpretation` og `red_promote_interpretations_batch` uændret.

**Hvad det ikke løser:** bindingen er stadig usynlig for læseren (review 35, §2.3 og U1), og en
normaliseringsregel for skrivemåde (16 af 27 `NO_MATCH`) kræver sin egen beslutning, fordi den
ændrer RPC'ens sammenligning.

**Næste skridt:** en errata til spec §8.2 og scriptet (variant af målfindingen over `proposed`,
maskinel accept, stikprøvetræk) planlægges som eget dagsværk. Review-budget efter
beslutningen 2026-09-23: kun restore ⇒ 1 + 1.

## BESLUTTET: 4.4's prod-kørsel parkeres, til 4.5 er bevist i restoren (2026-09-23)

**Besluttet (projektejer):** GO-pakken for 4.4's forslags-kørsel gøres færdig —
rehearsal på de endelige bytes, sidste uafhængige kodereview, runbook committet — men
selve kørslen i prod og deployet af #196's DDL, som den forudsætter, venter, til dagsværk
4.5 er gennemført mod restoren `daa43b_20260912192527`.

**Hvorfor, i vægtrækkefølge.**
1. **4.5 kræver ikke prod.** Spec §8.2 kører hele kæden — klausuler, runner, ingest,
   afgørelse, binding — i én restore, og §8.5 gør intet `produktionsverificeret`.
   Prod-kørslen er ikke på den kritiske vej mod trin 4's bevis.
2. **Forslag i prod har ingen værdi alene.** De bliver først brugbare, når et menneske kan
   afgøre dem, og den vej bygges i 4.5.
3. **En tidlig kørsel er dyr at gøre om.** 4.5 kan vise, at forslagenes facon skal ændres.
   Fortrydelse sker kun ved restore (beslutningen nedenfor), og en restore sletter alt
   skrevet i prod siden backuppen; backuppen lige før 4.4 lukker desuden 4.1c's
   fortrydelsesvindue.

**Konsekvens.** GO-pakken er bundet til commit, prod-dump og rehearsal. Når kørslen
genoptages, bindes den igen: nyt prod-dump, rehearsal mod det, nyt GO. Scripts og runbook
genbruges uændret, medmindre 4.5 ændrer writerens facon. Modenheden for
"Proposed-ingest" flyttes ikke af GO-pakken.

**Genoptages når** 4.5's pilotrapport (`interpretation-pilot-2018-20.md`) foreligger, og
projektejeren har besluttet, om 4.4's forslag og 4.5's afgørelser skal i prod samlet.

## BESLUTTET: review-budget og gater efter konsekvens (2026-09-23)

**Baggrund.** 4.4's prod-wrapper kostede fire uafhængige reviewrunder på planen og fire på
koden, et bibliotek på ~2200 linjer og en fejlmatrix på 30 cases — for en kørsel, der
skriver 84 usynlige `proposed`-forslag uden kanonisk delta. Hver runde fandt ægte fejl,
men af aftagende konsekvens; de sidste handlede om, hvad to samtidige genoptagelser gør.
Det er mønstret fra 2026-09-03 igen: sikkerhed på et mellemtrin fortrænger fremdrift mod
programmålet.

**Besluttet (projektejer):**
1. **Review-budget efter konsekvens.** Antal uafhængige reviewrunder (plan + kode):

   | Skrivningens konsekvens | Budget | Undtagelsesrunde |
   |---|---|---|
   | Kanonisk, `anon`-synlig, DDL, RLS/sikkerhed eller ikke fortrydelig | 2 + 2 | Ja, med projektejerens ja og begrundelse |
   | Kun det private lag, fortrydelig ved restore | 2 + 2 | Kun undtagelsesvis |
   | Kun restore eller disponibel base | 1 + 1 | Nej |

   En undtagelsesrunde er **smal**: den efterprøver kun de rettede fund og den kode, som
   rettelserne ændrede — ikke en ny, fri gennemgang. Efter budgettet tæller kun fund, hvor
   noget kan blive *skrevet* forkert (i prod eller i den bundne restore). Et fund, hvis
   værste udfald er et falsk STOP, er højst MINOR og dokumenteres i stedet for at rettes.
2. **Gate efter konsekvens.**
   - *Kanonisk eller `anon`-synlig prod-skrivning:* fuld gate — runbook,
     restore-rehearsal, fejlmatrix, uafhængigt review, udtrykkeligt GO.
   - *Prod-skrivning kun i det private lag, uden kanonisk delta:* runbook, backup, én
     rehearsal af den normale vej og fortrydelse ved restore; ingen fejlmatrix.
   - *Kun i restore eller disponibel base:* ingen prod-gate; færdig = én rigtig kørsel
     (regel 4 fra 2026-09-03).
3. **Værdi eller måling.** Hvert dagsværk ender med noget, en redaktør eller læser kan
   bruge, eller med en måling, der afgør et åbent spørgsmål — fx pris og redaktionel byrde
   ved en fuld udgave.

**Afgrænsning.** Reglerne gælder fremadrettet. 4.4's GO-pakke afsluttes efter sin egen
stopregel: kode-runde 4 er den sidste, og en tilbageværende BLOCKER parkerer pakken som
»ikke GO-klar« med fundlisten i stedet for en femte runde.

## BESLUTTET: 4.4's forslags-kørsel i prod fortrydes kun ved restore (2026-09-23)

**Kvittering fra projektejeren** for spec åbent punkt 11.5
(`docs/superpowers/specs/2026-09-06-trin4-fortolkningskaede-og-klausulgranularitet-design.md`
§7.4): der bygges ingen fortryd-funktion for `interpretation_proposal` i prod. Går
kørslen galt, er vejen tilbage en restore af backuppen, taget umiddelbart før apply.
Målt i koden samme dag: `red_reverse_reimport` håndterer kun `person_create`- og
`name_completion`-batches, så der findes heller ingen delvis fortryd-vej.

**Grundlaget.** Kørslen skriver kun `proposed`-fortolkninger, observationslinks og
maskinelle klausuldispositioner i det private lag — intet kanonisk delta, intet
`anon`-synligt. Forkerte forslag afvises af mennesket i 4.5 og bliver `rejected`; en
restore er kun til en ødelagt batch.

**Konsekvensen, sagt højt:** en restore sletter alt, der er skrevet i prod siden
backuppen — bogmærker og redaktionelle rettelser inklusive. Og fordi backuppen tages
lige før 4.4, bliver den det nye restorepunkt: 4.1c's åbne fortrydelsesvindue
(backup 2026-09-18) lukkes reelt, når 4.4 er kørt. Skrivepausen fra 4.1c-runbooken
(før dump → efter `VERIFY_OK`) gælder også her.

**Afgrænsning:** kvitteringen gælder kun `interpretation_proposal`. Den er ikke et
prod-GO for kørslen, som fortsat kræver sin egen runbook, rehearsal mod dagens backup
og et udtrykkeligt GO.

**Forkastet:** en batch-reversal-RPC — ny, utestet kode på den mest følsomme vej, med
egen plan, review og DDL-deploy, for en operation hvis fejl kun rammer det private
evidenslag. Samme begrundelse som for klausulerne (2026-09-17).

## BESLUTTET: `red_*`-fladen efterprøves af en vagt, ikke af allow-listen alene (2026-09-20)

**Baggrund.** Allow-listen i `db-rls.sql` nulstiller hele `red_*`-fladen og genåbner 74
eksakte signaturer. Den læste som om de 74 *var* fladen. Det er de ikke: 37 får deres grant
af senere, formålsbestemte blokke (1939 v50-writeren, reimport-writeren, #152's
narrative-record-flade). Målt mod prod: 126 `red_*`, 111 `authenticated`-kaldbare, 0
anon-kaldbare — og **nul drift** mellem prod og det, filen selv producerer.

**Det var altså ikke en sårbarhed.** Problemet var, at ingenting efterprøvede *summen*:
blev tallet 112, ville allow-listens egen `RAISE` ikke opdage det — den fanger kun en
*omdøbt* signatur blandt de 74.

**Valgt:** en fail-closed slut-vagt, der kræver at hver `authenticated`-kaldbar `red_*`
står på den samlede gennemgåede flade, at ingen er anon-kaldbar, og at `service_role` holder
sig inden for en eksakt autorisations-liste. De 74 leveres af allow-listen selv gennem en
session-lokal tabel.

**Fravalgt: at duplikere de 74 i vagten.** Så ville kontrolmekanismen selv blive en kilde
til drift — to lister der kan komme fra hinanden.

**Fravalgt: præfiks-match på de 37.** En ny `red_apply_reimport_*` ville glide igennem
ubemærket, og det er netop den slags, en allow-liste skal fange.

**Versionsbevidst, fordi ACL-autoriteten er det.**
`private.apply_narrative_record_contract_acl(narrative_record_contract_version())` anvender
forskellige splits pr. version: v1 åbner fire legacy-indgange (i alt 102), v2 åbner 13 andre
(i alt 111). En flad liste over begge ville acceptere et v2-grant på en v1-base og omvendt.
Ukendt eller NULL version afvises eksplicit — en fremtidig v3 må ikke lydløst få v2's
forventningsmængde påtvunget.

**Prisen, sagt højt:** en ny writer-signatur kræver nu en tilføjelse to steder (allow-listen
eller vagtens liste). Det er hensigten — et grant uden en gennemgang er præcis det, vagten
findes for at forhindre. Fejlbeskeden siger det.

## BESLUTTET: leaked password protection kan ikke slås til på Free tier (2026-09-20)

Supabase-advisoren flager `Leaked Password Protection Disabled`. Fundet kan **ikke** lukkes
på den nuværende plan: dokumentationen siger direkte, at funktionen er *"available on the
Pro Plan and above"*. Projektejeren har bekræftet, at knappen er utilgængelig i dashboardet.

Funktionen ville slå brugernes kodeord op mod HaveIBeenPwned's Pwned Passwords API og afvise
kendte lækkede kodeord.

**Status: parkeret på tier, ikke på prioritering.** Den skal ikke stå som en åben opgave,
nogen forsøger at løse igen — der er intet at gøre uden en planopgradering. Genbesøg, hvis
projektet nogensinde flytter til Pro (samme sted som backup-manglen, der også er en
tier-begrænsning, jf. `CLAUDE.md` §Faldgruber).

**Gratis og uafhængigt af dette**, samme skærm (`Authentication → Sign In / Providers →
Email`): minimum kodeordslængde (mindst 8) og krav om tegntyper (cifre + små + store +
symboler). De to har selvstændig værdi og er ikke afhængige af Pro.

## BESLUTTET: medie-indkapslingen sendes uden at lukke rettighedsorakelet (2026-09-20)

**Afgjort af projektejeren** efter adversarial Codex-review (`gpt-5.6-sol`), som gav
NO-GO på grenen `fix/medie-indkapsling`.

**Fundet.** `media_rettigheder_ok(mid)` er `SECURITY DEFINER` og kaldbar af `anon`. Den
svarer `true` for et medie der er rettighedsfrigivet (`maa_publiceres` + `upload_status
='klar'`), **også når mediet er skjult** fordi det afbilder en levende/privat person.
En gæst kan dermed skelne "skjult medie findes og er frigivet" fra "findes ikke". Det er
samme orakel-standard, som filen selv anvendte på `family_offentlig` 2026-09-19, hvor
blot eksistensen blev regnet for en lækage.

Et revoke på funktionen alene lukker det ikke: `entitet_offentlig('media', id)`
reproducerer nøjagtig samme gate og er selv grantet til `anon`, fordi politikkerne
bruger den.

**Målt på prod-kopien (2026-09-20):** 0 af 13 medier er skjulte overhovedet, og dermed
0 rettighedsfrigivne-men-skjulte. Orakelet har i dag intet at fortælle. Latent, ikke
harmløst — det afgør hastegraden, ikke om det skal rettes.

**Valgt:** send indkapslingen nu; rettighedsorakelet får sin egen opgave.

**Hvorfor.** Grenen er en ren forbedring: den lukker to *aktive* orakler
(`media_afbilder_skjult` = PII-orakel, `media_id_for_object` = sti-eksistens-orakel)
uden at røre rettighedsgaten. Codex' NO-GO handler om noget grenen *ikke* lukker, ikke
om noget den ødelægger.

**Fravalgt: at lukke det i samme gren.** `entitet_offentlig`s media-gren fodrer
politikkerne på `note`, `narrative` og `text_mention`. Ændres den, kan noter og
narrativer, der i dag er synlige, forsvinde fail-closed. Det kræver sin egen
før/efter-måling mod læsefladen og hører ikke hjemme i en ændring, hvis hele pointe er
at anons synlige mængder skal være byte-identiske.

**LUKKET SAMME DAG** (PR #206, `036176f`, anvendt i prod 2026-09-20). Kontraktspørgsmålet
viste sig ikke at være et spørgsmål: `entitet_offentlig`s media-gren gatede kun på
rettigheder og lod derfor fakta om et GDPR-skjult billede være læsbare — det var en ægte
lækage, ikke kun et orakel, og skulle rettes uanset hvordan man svarede på orakel-spørgsmålet.
Grenen gater nu på `media_synlig_anon`, og `media_rettigheder_ok` er lukket for både anon og
authenticated. Se changelog 2026-09-20.

## BESLUTTET: klausul-projektionen er et udgaveneutralt delta-tjek, ikke en udvidelse af 1939-gaten (2026-09-17)

**Afgjort af projektejeren** (vej C af tre) for spec §11.1, issue #195.

**Baggrund.** Fase-pakke-runbookens værktøj (`reconcile_evidence_phase_gate.py` m.fl.,
~9.000 linjer) ligger kun på den umergede gren `codex/finish-156-158`. #170 udelod det
bevidst som udgavespecifikt og INCOMPLETE. Det er låst til 1939/source 3's otte
historiske faser (`HISTORICAL_PHASE_CONTRACTS`), mens 4.1c's 591 records er 2018-20
(source 1), skrevet af 149a/149b, som gaten ikke kender. En prøve-merge gav én
docs-konflikt og 215 grønne tests — koden virker, men passer ikke til opgaven.

**Valgt (C):** en læse-kun projektion (ejer + `anon` i ét snapshot) og en komparator uden
databaseadgang, som beviser én kørsels delta mod en godkendt måldatabase.

**Fravalgt:**
- **A — håndskrevet bidrag i runbooken, som 149a/b.** Runbooken forbyder selv manuelt
  konstruerede bidrag; afstemningen ville være en erklæring, ikke et bevis.
- **B — merge og generalisér 1939-gaten.** Omgør #170, kræver et nyt historisk scope
  (149a → 149b → 4.1c), og 149a/b kan formentlig ikke bindes bagudrettet.

**Prisen, sagt højt:** C beviser ikke historisk fuldstændighed og dækker kun de navngivne
tabeller; helrækkehashes kræver redaktionspause i vinduet. Fortolknings-projektionen
(4.4) står i #196.

**Review:** Codex `gpt-5.6-sol` gav NO-GO i tre runder før kode (runde 1: 7 BLOCKER; runde
2: 1 ny BLOCKER + 5 delvist lukkede; runde 3: yderligere fund), GO i runde 4. Rettet:
manifest-hashen genberegnes, én batch og én
kørsel bundet til writer-profilen, writer-invarianter tjekkes, klausulinventaret filtreres
ikke på ankre og sammenlignes på hele rækker og dispositionshistorik, ældre hændelser skal
være bevaret, `anon`-hashes er med, målidentiteten er bundet til en eksplicit DSN,
rehearsal-stop er kode. Overdraget/indsnævret: profilrækkens prod-indsættelse hører til
4.1c's GO-pakke; autorisations-, batch- og kørselsrækker afstemmes kun i projekterede
felter; resttilliden er, at DSN'en er prod.

**Fund:** 4.1c-rehearsalens »kanonisk lag identisk« (`kanonisk()` i det private
apply-script) var en hash af `count(*)` pr. tabel. Den erstattes af helrækkehashes.

## BESLUTTET: 4.1c's klausulkørsel i prod fortrydes kun ved restore (2026-09-17)

**Kvittering fra projektejeren** for spec §4.1.5
(`docs/superpowers/specs/2026-09-06-trin4-fortolkningskaede-og-klausulgranularitet-design.md`):
der bygges ingen fortryd-funktion for `clause_evidence` i prod. Går klausulkørslen galt,
er vejen tilbage en restore af backuppen, taget umiddelbart før apply.

**Konsekvensen, sagt højt:** en restore sletter også alt andet, der er skrevet i prod siden
backuppen — redaktionelle rettelser inklusive. Apply-scriptets stopport på `change_set`
oprettet efter backup-start (indført ved skemadeployet 2026-09-17) mindsker vinduet, men
lukker det ikke.

**Afgrænsning:** kvitteringen gælder kun `clause_evidence`. Den arver ikke til
`interpretation_proposal` (4.4), hvor prod-fortrydelse fortsat ikke er designet (spec åbent
punkt 11.5), og den er ikke i sig selv et prod-GO for kørslen. Klausulkørslen kræver
fortsat en klausul-projektion i fase-pakke-gaten (spec åbent punkt 11.1) og sit eget GO.

**Forkastet:** en reversal-RPC for klausuler. Klausuler er append-only evidens uden
kanonisk delta; en særlig fortryd-sti ville være ny, utestet kode på den mest følsomme
vej, for en operation hvis fejl kun rammer det private evidenslag.

## BESLUTTET: reviewsignalet bor i menneskearket, ikke i en kolonne (2026-09-15)

**Baggrund.** 4.3b's ene usande claim var en **sproglig** fejl: »…var død 1353 (23. april),
**da** hans sønner … solgte landsbyen« — datoen er salgets, ikke dødsfaldets. Begge claims
stod ordret i teksten. Fejlen kan altså ikke fanges maskinelt, men 4.5's menneske skal
alligevel kunne se, hvilke claims der fortjener ekstra opmærksomhed. Hvor bor det signal?
En klausul-disposition kan ikke bære det: flere claims kan citere samme klausul.

**Forkastet: `proposal_flags jsonb` på `private.interpretation`.** Forespørgbar og følger
claimet — men **rækkefølgen havde allerede afgjort prisen**. 4.4's ingest var kørt, så de 84
forslag stod i den restore, 4.3b-4.5 deler (spec §3). Kolonnen skulle ind via writerens
lukkede payload-nøglesæt, og writerens guard er fail-closed pr. `interpretation_key`
(`REIMPORT_WRITER_INTERPRETATION_PROPOSAL_EXISTS`), mens replay kortslutter på batch-niveau.
Valget ville derfor koste enten en genkørsel af hele 4.4 på frisk base — altså kassere den
base, 4.5 skal bruge — eller et `UPDATE` uden om `private.reimport_event` og uden om
tabellens versionsdisciplin (`interpretation_key`/`version`/`supersedes_id`).

**Forkastet: udskyd valget til 4.5.** Planens eget krav var et valg, ikke et »eller«. Efter
4.4's ingest bliver kolonnen kun dyrere, aldrig billigere.

**Besluttet: bedømmelsesarkets forudfyldte anbefalingskolonne er eneste kanal.** Spec §8.2
foreskriver allerede arket (token pr. linje, forudfyldt anbefaling, hash-bundet ved
godkendelse), og `build_43b_judgement_sheet.py` renderer det mønster i forvejen. Ingen DDL i
trin 4, ingen fjerde umigreret migration oven i de tre, der allerede venter på prod-GO.

Dertil: efter at H2 er opgivet som maskinel regel, er alt et flag kunne bære i dag
**afledeligt** af eksisterende kolonner — `confidence`, `persona_role`, antal citerede
klausuler, klausulens `clause_flags` (`unknown_abbreviation`, #189's 3-tegns `VI.`) og
`value_kind`. Datamodellens invariant 4 siger netop, at afledte værdier ikke persisteres.

**Prisen, sagt højt:** signalet lever uden for databasen, indtil afgørelsen skrives ind med
`red_decide_interpretation`. Mistes arket, mistes signalet — derfor er hash-bindingen ikke
valgfri.

**Genåbningskriterium:** måler 4.5, at redaktøren har brug for signalet forespørgbart *efter*
afgørelsen (fx til trin 6's UI), er `proposal_flags` en additiv kolonne på en base, der
alligevel skal bygges om. Beslutningen lukker ikke den dør; den omvendte vej findes ikke.

Skrevet som errata til §8.2 i
`docs/superpowers/specs/2026-09-06-trin4-fortolkningskaede-og-klausulgranularitet-design.md`.

## BESLUTTET: `persona_role` bor i genimportprofilen, ikke i prædikatvokabularet (2026-09-15)

**Baggrund.** Spec §7.2 deler claims i to: dem om recordens persona (`principal`) og dem i
form `mention`/`relation`, som får `source_persona_id IS NULL` og stempler deres klausuler
`afventer_identitet`. 4.3b målte 8 `event.*`-claims — `event.appointment`, `event.dismissal`,
`event.acquisition` — som handler om hovedpersonen, men ikke har `person.`-præfiks. Det samme
gælder `heraldry.*`, `lineage.*`, `genealogy.*` og `image.*`. De er ingen af §7.2's to slags.

**Forkastet: »ikke `person.*` → `other`«.** Den ville give de otte persona `NULL` og stemple
deres klausuler `afventer_identitet` — claims om hovedpersonen ville se ud som claims om en
uidentificeret tredjepart.

**Forkastet: udled rollen af præfiksets form.** Det er 4.2's kind-afledningsfejl igen. Det gæt
kunne ikke skelne `event.marriage` fra `relation.marriage`, og et gæt her kan det heller ikke.

**Forkastet: rollekolonne i `private.interpretation_predicate`.** Den ville kræve DDL og
hævde, at rollen er en egenskab ved prædikatet globalt. Det er den ikke: `relation.marriage`
og `event.marriage` kan beskrive samme begivenhed og have hver sin rolle, fordi rollen
handler om *hvis record* claimet sidder i — en operations-egenskab, ikke en vokabular-egenskab.

**Besluttet: et eksplicit, versioneret `persona_role_map` i genimportprofilen.** Profilen er
under `requires_human_go_for_change`, så en ændring kræver en ny profilversion; kortets
version skrives i manifestets `provenance`, så hver kørsel bærer hvilket kort der gav
rollerne. Kortet er fail-closed — et ukendt prædikat giver ingen rolle, og builderen afviser
claimet frem for at gætte (»ukendt rolle« er et af femtals-regnskabets tal, og det var 0).

**Prisen, sagt højt:** kortet er udgavespecifikt og skal skrives igen for 1939. Og matchningen
er præfiksbaseret, så et nyt prædikat under et kendt præfiks arver rollen stiltiende. Det er
acceptabelt, fordi 4.5 er menneskegatet, men et prædikat hvis rolle afviger fra præfiksets
**skal** have sin egen længere nøgle. Derfor vinder længste præfiks, og et selvmodsigende kort
rejser frem for at vælge.

Skrevet som errata til §7.2 i
`docs/superpowers/specs/2026-09-06-trin4-fortolkningskaede-og-klausulgranularitet-design.md`.

## BESLUTTET: tærskler og opdeling for dagsværk 4.3b (2026-09-12)

**Baggrund.** Plan 4.3b afgør, om modellen kan udtrække brugbare fakta af ægte DAA-prosa.
Anden læser påpegede, at et enkelt procenttal kun måler præcision: en model, der returnerer
ét sikkert claim og overspringer resten, ville score 100 % og dermed få grønt lys til et
ubrugeligt spor. Kriteriet blev derfor delt i fem mål, og planen fik til opgave at foreslå
tal frem for at bede projektejeren opfinde målemetoden.

**Besluttet (projektejer, 2026-09-12):** de foreslåede tærskler gælder, og afvigelse E
(ti records kørt som 5 + 5) er godkendt.

| Mål | Nævner | Tærskel |
| --- | --- | --- |
| Præcision — claimet er sandt ifølge teksten | alle claims | ≥ 90 % |
| Klausulbinding — citerer den rigtige klausul | alle claims | ≥ 90 % |
| Ordrethed — værdien er ordret hvor prædikatet kræver det | claims m. ordret krav | ≥ 95 % |
| Dækning — andel af annoterede udsagn, modellen fandt | annoterede udsagn | ≥ 60 % |
| Brugbarhed — records med mindst ét korrekt claim | ti records | 10/10 |

Uanset procenterne standser sporet øjeblikkeligt ved to fejltyper: et claim om en **levende**
person, eller et claim der citerer en klausul fra en **anden** record.

**Grundlaget er et kvalificeret skøn, ikke empiri.** Projektejeren tilkendegav, at der ikke
foreligger et informeret grundlag for at ændre tallene, og accepterede dem som de er. Det er
en bevidst afgørelse, ikke en forglemmelse: pointen er ikke, at 90 er det rigtige tal, men at
**der står et tal før kørslen**, så et resultat ikke kan bortforklares bagefter. Første
kørsel er netop det grundlag, der mangler — tærsklerne revideres efter 4.3b, hvis den viser,
at de sidder forkert.

**Afvigelse E.** §6.5 kræver ti records. De køres som to bundter på fem, så prisen for at
opdage en promptfejl halveres. Alle ti defineres **før** første kald og køres under samme
frosne profil, prompt, model og outputskema; ændres prompten undervejs, nulstilles beviset,
og ti nye records køres under den nye version.

## BESLUTTET: ingen prisberegning i fortolkningskæden — afvigelse D (2026-09-12)

**Baggrund.** Spec §6.4 (godkendt 2026-09-06) kræver, at manifestet bærer en omkostning
regnet ud fra en pinnet `pricing`-tabel pr. model, og at en model uden pris stopper kørslen.
`cost_usd` har ligget som felt i `BatchManifest` siden før trin 4. Plan 4.3a's Task 4 skulle
fastlægge skema og cost-formel; anden læser (R10) påpegede, at formlen krævede flere
selvstændige afgørelser — tæller `reasoning_output_tokens` som output, hvordan prissættes
`cached_input_tokens` og `cache_write_input_tokens`, valuta, kildedato, afrunding.

**Besluttet (projektejer, 2026-09-12): prisberegningen udgår.** Kørslerne afregnes over
abonnement, ikke pr. token (§6.7 anerkender det selv), så en kroneomregning ville være et tal
uden modstykke i virkeligheden — og et tal, der ville se lige så autoritativt ud i manifestet
som et målt. Vurderingen er, at det er overengineering i forhold til opgaven: at importere
årbøgerne.

**Hvad der beholdes.** De rå tokental fra Codex' `usage` (fem felter) registreres fortsat.
De koster intet at samle op, de kommer med svaret, og de er det, der faktisk afgør, om en
større kørsel kan gennemføres inden for kvoten. Det er kvoten, ikke kronebeløbet, der er den
bindende grænse.

**Samme afgørelse omfatter eskaleringsgaten.** §6.4 kræver også, at kun validator-flaggede
records må bruge `gpt-5.6-sol`. Den implementeres ikke: runneren vælger ikke selv model, og
der findes ingen automatisk eskalering at gardere sig imod — gaten ville værne mod noget, der
ikke kan ske af sig selv. `escalation_reason` håndhæves fortsat af den eksisterende kode.
Tilføjes den dag, en kørsel faktisk har brug for den stærkere model.

**Virkning.** `pricing_version` er fjernet fra `BatchManifest` og fra `reusable`. Task 4's
Step 2-3 og Step 7 udgår, så dagsværkets Task 4 er reduceret til prompt-bindingen alene.
Budgetter opgøres i tokens. `BatchManifest` bærer en kommentar om, at fraværet er bevidst, så
en senere læser ikke tilføjer det igen som en oversigelse.

## BESLUTTET: Tre spec-afvigelser for dagsværk 4.3a — A, B og C (2026-09-11)

**Baggrund.** Plan 4.3a (`docs/superpowers/plans/2026-09-11-trin4-4-3a-runner-og-forbrug.md`)
rejste tre afvigelser fra den godkendte trin 4-spec. To blev fundet ved måling, én ved
kodeeftersyn. Codex `gpt-5.6-sol` læste planen som anden læser (decisions 2026-09-06, valg 3)
og fandt 12 fund, heraf tre blokerende.

**Besluttet (projektejer, 2026-09-11): GO til alle tre.** C blev givet betinget — »hvis det er
muligt« — og muligheden er efterprøvet empirisk samme dag, se nedenfor.

**A. `--ignore-user-config` ind i §6.2's flagliste.** `--ignore-rules` dækker kun
execpolicy-filer; brugerens `~/.codex/AGENTS.md`, `config.toml` og tre brugerskills injiceres
stadig og udgør 6.288 af 21.554 input-tokens. Afgørende er ikke besparelsen, men at §6.2
hash-binder prompten (`prompt_sha256`) for at gøre kaldet reproducerbart — mens brugerens
private AGENTS.md ligger uden for hashen og kan ændre sig usynligt mellem to kørsler.
*Fravalgt:* at leve med en hash, der kun dækker en del af konteksten.

**B. `extract-prompt.md` omdøbes ikke; der skrives en ny prompt.** Spec §6.2's formulering
byggede på en antagelse, som ikke holdt ved eftersyn: ingen kode binder profilens
`prompt_version` til en fil (det er en ren streng), versionerne er forskellige
(`evidence-extract-1.0.0` mod filens `2026-07-29b`), filens indhold er den gamle trin ③-vej
(skriver `work/extracted/*.json` med Write, validerer mod `extraction-schema.json`), og
`SKILL.md:104` bruger den stadig. En omdøbning ville give en fil, hvis navn lyver om
indholdet, og samtidig bryde den gamle vej. *Fravalgt:* omdøbning som spec'en foreskrev.

**C. »Én record ad gangen« håndhæves af operativsystemet, ikke af prompten.** Kanarietesten
viste, at `--sandbox read-only` ikke er en læsegrænse: modellen eksekverede en
shell-kommando og læste en fil uden for `-C`. Kravet er derfor en OS-håndhævet grænse.

**C's mulighed er MÅLT, ikke antaget (2026-09-11).** macOS Seatbelt (`sandbox-exec`) kan
håndhæve grænsen om `codex exec`:

- Deterministisk adgangstest uden model: `work/`, `work_1939_stamtavle/`, `work_presens/`
  og `~/.private/` gav alle `rc=1` (nægtet), mens `docs/` og call-dir forblev tilgængelige.
- Modeltest mod en **syntetisk** spærret mappe: modellen forsøgte aktivt (»med en alternativ
  læsemetode«) og svarede `KAN IKKE LÆSE`. Kanariestrengen optrådte ikke i hændelsesstrømmen.
- Codex kører normalt inde i profilen (`usage` rapporteres; 15.256 input-tokens).

**Formen blev strammet samme dag til en ægte allowlist.** Første udgave var deny-baseret
(nægt de kendte PII-mapper) med den svaghed, at en ny mappe ikke ville være dækket. Den
endelige form lukker **hele hjemmemappen** for læsning og åbner kun `~/.codex`, `~/.local` og
call-dir. De tidligere `EPERM`-fejl skyldtes ikke manglende stier, men at kaldet blev startet
fra en mappe, profilen selv spærrede — processens arbejdsmappe skal ligge uden for
spærringen.

**Restpunkt.** Codex' egen `~/.codex/auth.json` er stadig læsbar for modellen; det er en
forudsætning for at CLI'en kan køre. Ingen forværring i forhold til i dag, men ikke lukket.
Registreret som Task 2 Step 1c.

**Konsekvens for planen:** Task 2's isolationsgate er bestået i princippet, så 4.3 standser
ikke. Task 2 strammer profilen mod en allowlist og gør adgangstesten til et fast trin.

## BESLUTTET: Prædikatvokabularet ejes af databasen, ikke af extractoren (2026-09-11)

**Baggrund.** Fortolkningslagets lovlige prædikater fandtes to steder: en hårdkodet
`ALLOWED_PREDICATES` i `evidence_extract.py` og ingenting i databasen. De to kunne drive
fra hinanden, uden at noget opdagede det.

**Besluttet.** `private.interpretation_predicate` er eneste sandhed — navn, udsagnsform
(`interpretation_kind`), §7.3-kategori og værdiform (`value_kind`). Extractoren læser en
**genereret, byte-verificeret projektion** af tabellen
(`references/interpretation-predicates.json`), som CI sammenligner med databasen på begge
migrationsstier. Filen kan kun ændres via `--write` mod en base med gældende skema.

**Afvist alternativ:** en oversættelsestabel mellem extractorens navne og databasens. Den
ville have bevaret to navnerum og gjort driften mulig igen, blot ét led længere væk.

**Udsagnsformen udledes af tabellen, ikke af præfikset.** Det gamle gæt
(`life_event.*` → event, `relationship.*` → relation, ellers property) kan ikke skelne
`event.marriage` fra `relation.marriage`, som er to forskellige udsagn om samme begivenhed.

**Komposit-FK frem for to uafhængige kontroller.** `private.interpretation` refererer
`(predicate, interpretation_kind)` samlet, så udsagnsformen bindes til prædikatet i stedet
for blot at sameksistere med tabellens eget fireværdi-CHECK. FK'en er erklæret **inline**
som tabel-constraint, ikke som `ALTER TABLE`: en kontrakttest matcher på, at
`CREATE TABLE private.interpretation` og `CREATE TABLE private.interpretation_observation`
står som naboer, og en `ALTER TABLE` imellem dem ville vælte et andet CI-job.

**Fixture-prædikater omdøbt frem for at slække formatinvarianten.** `db-verify.sql` — som
kører **mod prod** — indsatte fire prædikater uden punktum (`death_date`, `fake_approval`,
`terminal_status` og ét skjult i en `dblink_exec`-streng med fordoblede apostroffer). De er
omdøbt til `verify.*`, så PK-formatet `^[a-z_]+(\.[a-z_]+)+$` kan stå uændret. Alternativet
— at løsne formatet, så fixtures passede — ville have gjort produktionsverifikationens
behov til datamodellens regel.

**Prod-siden skal have sin egen assertion.** 4.2's verifikation lå først kun i
`tests/sql/`, som alene kører i CI. `db-verify.sql` har nu en `OK: #147`-blok; seed-antallet
asserteres som `>= 42`, så senere dagsværk kan tilføje prædikater uden at gøre
produktionsverifikationen rød, mens fixture-rækkerne tælles præcist.

**Målt før beslutningen.** Prod har 0 fortolkninger og 5 promotion-regler, alle dækket af
seedet med samme udsagns- og værdiform — så FK'en kan indføres uden at ændre prods
promotion-adfærd. Rapport:
`docs/evidensbaseret-genimport/interpretation-predicate-147-rehearsal.md`.

## BESLUTTET: Regelversion 2 for klausul-segmenteringen — profil v1.2.0 (2026-09-10)

**Baggrund.** 4.1b's kørsel på alle 591 helposter viste 424 klausuler flagget
`unknown_abbreviation`, fordelt på 332 records. De 153 tokens, der faktisk blokerede en
split, blev udtrukket og lagt frem for projektejeren som tokens uden kontekst — jf.
profilens `requires_human_go_for_change`.

**Besluttet (projektejer, 2026-09-10):** GO til `clause-rules-2018-20-v2` og profilversion
`1.2.0`.

**Sådan blev listen kurateret.** 113 tokens er tilføjet (91 → 204 forkortelser): almindelige
danske forkortelser, flerpunkts-forkortelser (`s.å.`, `m.a.`, `bl.a.` …), akademiske grader
(`cand.*`, `dr.*`, `Ph.d.` …), ordener og dekorationer (`D.M.`, `R.St.`, `Pr.R.Ø.1.` …) og
militære enheder. **Kun tokens, der med sikkerhed er standardforkortelser, kom med.** 26
tokens er bevidst udeladt og står stadig som flag: enkeltbogstaver (`a.`, `u.`, `(b.`),
almindelige ord foran et ægte punktum (`død.`, `maj.`) og dato-/talintervaller
(`febr.-31.`, `95.-97.`). At tilføje dem ville slukke et flag uden at vide hvorfor; flaget er
netop den redaktionelle kø for ægte tvivl.

**Virkning.** Tilføjelserne ændrer ikke segmenteringen — tokenerne blokerede allerede — kun
flagtallet: 424 → 53, fordelt på 45 records. En separat motorrettelse gav to klausuler
tilbage: et punktum efter en lukkeparentes afslutter sætningen.

## BESLUTTET: GO på extraction-profil v1.1.0 + implementering af trin 4 (2026-09-10)

**Baggrund.** PR #172 (spec rev. 3 + planer 4.1a-4.2) blev merget til `main` 2026-09-10.
Beslutning 1 ovenfor kræver projektejerens GO, før profilen får en ny version; plan 4.1b
indfører `clause_rules` i 2018-20-profilen som version 1.1.0.

**Besluttet (projektejer, 2026-09-10):**
1. **GO på profil v1.1.0.** `clause_rules` må tilføjes additivt til 2018-20-profilen i
   `.claude/skills/daa-extract/references/extraction-profiles.json` som version 1.1.0.
   En senere v1.2.0 (fx justeret `gap_charset` efter 4.1b's måling) kræver et nyt GO.
2. **Implementeringen udføres af sessionen, ikke af projektejeren.** Den oprindelige plan
   (»jeg implementerer selv med en anden model«) er ændret: Claude implementerer planerne
   ét dagsværk ad gangen, og Codex (`gpt-5.6-sol`/`terra`) bruges til kodning og især til
   review — herunder anden-læser-rollen i beslutning 3 ovenfor, nu hvor Codex-kvoten er
   nulstillet.

## BESLUTTET: Roadmap-trin 4 aktiveret — seks valg for fortolkningskæden (2026-09-06)

**Baggrund.** Trin 1-3 (#152, #153, #149) blev anvendt og efterverificeret i prod
2026-09-05/06 (GO 1-4). Projektejeren bad om at fortsætte til trin 4 (#147/#148).
Spec'en `docs/superpowers/specs/2026-09-06-trin4-fortolkningskaede-og-klausulgranularitet-design.md`
blev skrevet af PM-rollen, godkendt sektionsvis, læst uafhængigt to gange (Opus; Codex-kvoten
var opbrugt til 2026-09-09) og revideret til revision 3. Fire planer (4.1a-4.1c, 4.2) er
skrevet; planer for 4.3-4.5 afventer målinger fra 4.1b/4.3a.

**Besluttet (projektejer, 2026-09-06):**
1. **Model-backend:** `codex exec` med profilens frosne `gpt-5.6-terra`/`gpt-5.6-sol`;
   modelpolitikken ændres ikke, profilen får additive nøgler i nye versioner med GO.
   Fravalgt: `claude -p`/Sonnet.
2. **Skrivevej:** to nye elementoperationer i #153's generelle writer (`clause_evidence`,
   `interpretation_proposal`). Fravalgt: separate ingest-RPC'er.
3. **Anden læser:** uafhængig maskinel læser (Opus; Codex `gpt-5.6-sol` når kvoten tillader)
   af spec og hver plan, derefter projektejerens afgørelse.
4. **GDPR-udelukkelse for modelkald:** regel 1-4 (hovedperson levende/uafklaret; partner
   eller barn markeret levende; partner uden dødsdato med vielse 1950+ eller uden vielsesdato;
   tekstfilter "f." + fødselsår 1950+), målt 2026-09-06: 541 afdøde hovedpersoner, 13 ekstra
   udelukkes af regel 2, 62 poster berørt af regel 3's grundlag, 2 af regel 4.
5. **Behandlingsgrundlag:** projektejeren accepterer ChatGPT-abonnementet (ikke API-nøgle med
   særskilte databehandlervilkår) som grundlag for behandling af afdødes kildetekst; skift til
   API-nøgle er en ny beslutning.
6. **Promotion i trin 4 er binding, ikke oprettelse:** accepterede fortolkninger bindes til
   eksisterende, tekstidentiske assertions; nye fakta/personer fra fortolkninger er uden for
   trin 4.

**Målt undervejs (læse-kun, lokal prod-kopi):** begge udgaver har én helpost-observation pr.
record med 1:1-mention; 2018-20 har ingen strukturelle records; helposter har ingen
linjeskift; promotion-RPC'en opretter intet kanonisk; `red_decide_interpretation` og
promotion-RPC'erne findes men kaldes af ingen.

## BESLUTTET: #152-cutover-runbookens reviewer-krav tilpasset enkeltmandsprojekt (2026-09-05)

**Baggrund.** `docs/runbooks/narrative-record-key-cutover.md` kræver to navngivne lokale
reviewere (én for record-/legacy-beslutningerne, én for hashes, mængder og databaseidentitet)
samt en skriftlig foreløbig autorisation og en ekstern ejer af writer-traffic-holdet.
Projektet har én udvikler.

**Besluttet (projektejer, 2026-09-05):** Projektejeren er eneste menneskelige reviewer og
godkender beslutningslisterne (alle record-baselines »godkend«, alle legacy-kandidater »bevar
som overgangsdata« — samme som rehearsalen). Kontrol-sessionen (Claude) udfører den
uafhængige verifikation af hashes, ID-mængder, tællinger og databaseidentitet og dokumenterer
den i cutover-rapporten. Projektejerens »GO 2« i chatten er både foreløbig autorisation og
slut-GO; writer-traffic-holdet ejes af projektejeren (ingen redigering under cutover).
Prod-skrivninger udføres af projektejeren selv via forberedte scripts, fordi harnesset
blokerer sessionens egne prod-skrivninger. Fravalgt: at finde en anden reviewer (ingen findes)
eller at springe hash-verifikationen over (den er billig og fanger drift).

## BESLUTTET: Styringsregler efter PM-gennemgang + opdeling af #149 (2026-09-03)

**Baggrund.** En læse-kun gennemgang 2026-09-03 viste, at retningen fra 25/8
følges (C3 → #152 → #153 → #154/#155 → #157), men at roadmappens trin 3-4
(#149, #147/#148) stod på nul, mens ~180 commits/~54k linjer siden 29/8 gik
til trin 1-2, hærdning og tests. Styringsdokumenterne holdt ikke alene, fordi
(a) "ét aktivt programmål ad gangen" ikke blev håndhævet — seks spor kørte
parallelt samme uge — og (b) den, der skrev planen, også besvarede de seks
adgangskrav selv.

**Besluttet (projektejer):**
1. **Ét aktivt programmål ad gangen** håndhæves: nye worktrees åbnes kun for
   det aktive mål og for en registreret kontrolleret afbrydelse.
2. **Anden læser før kode.** Adgangskravene i `roadmap.md` besvares af den,
   der planlægger, og efterprøves af en anden (PM-rollen) før implementering.
3. **Én dags synligt trin.** En plan leverer ét synligt, testbart trin på højst
   én dag; større arbejde deles.
4. **Færdig = én rigtig kørsel.** Definition of done for enhver task er én
   kørsel mod rigtige data i en øvebase (restore), ikke grønne syntetiske
   fixtures alene.
5. **Issues mærkes** `roadmap` / `afventer-prod-GO` / `parkeret` /
   `uden-for-genimport` / `kontrolleret-afbrydelse`; #160-#163 er parkeret,
   #164 er kandidat til kontrolleret afbrydelse, #159 er løst i kode.

**#149 opdelt i 149a og 149b.** #152's kontrakt afviser upsert på
legacy-narrativer (§6.2), kræver accepteret persona-identitet og reserverer
`legacy_migrated` til #149 uden writer (§4.3). 149a = kilderegnskab (rendition,
591 records, forekomster, ankre) gennem #153's writer, nul kanonisk delta.
149b = generel `legacy_migrated`-writer + identitet fra `person_external_id`,
egen spec efter inventeringen. Roadmap-trin 3 er uændret; rækkefølgen inden i
trinnet er 149a → 149b.

**149a: afvigelser målt i koden (2026-09-03 aften).** (1) *Reversal findes ikke for
en ren source_evidence-batch*: `red_reverse_reimport` kræver `activated` + ét
name_completion-barn, og der er ingen sletningsvej for source records/ankre.
Erstatningsbevis: nul kanonisk delta (aggregat-hash), observeret fail-closed
`REIMPORT_WRITER_REVERSAL_INVALID`, gendannelse ved restore fra 0600-backup.
**Kvitteret af projektejeren 2026-09-03 aften** (spec §10): fortryd af 149a sker ved restore, ikke ved et kald. (2) »Eksakt
delstreng« måles i en whitespace-normaliseret projektion med offset-kort, fordi
`segment.py` selv normaliserer; ingen fuzzy-match. (3) Anker-evidens bæres i
payload (`anchor_method`, `segment_version`, `verbatim_sha256`), da writeren
hardkoder evidensfeltet. (4) Paritet mod juni-udtrækket måles på mængden af
post-adresser. (5) `preview_sha256` bindes til preview-artefaktets filbytes;
batchen kan derfor ikke kædes til name_completion (irrelevant for 149a).
**Fund mod #153:** migrationsguarden `REIMPORT_LEGACY_IN_FLIGHT_MIGRATION_BLOCKED`
afviser `finalized` reimport-batches; 1939 fase A-batchen er og forbliver
`finalized` → blokerer 149a's ægte rehearsal og formentlig #153 i prod.

**BESLUTTET (projektejer, 2026-09-03 sen aften): #153-guarden rettes generelt.** Prod
bekræftede læse-kun, at 1939 fase A-batchen `328a813a…` står `finalized` (584
source_evidence / 0 person_creates); `reimport_writer_upgrade`-guarden ville derfor
blokere #153 i prod. Valgt vej (a): `finalized` accepteres som terminal for
reimport-batches uden personoprettelser, evidensbundet (consumed autorisation,
observed = expected = autorisationens expected; ingen børn, kun source_evidence-events
i autoriseret antal, intet name_completion-resultat, ingen cutover/reversal-
autorisation). Fravalgt (b): et engangs-terminaltrin i prod for netop denne batch —
dækker ikke næste bog. Bevist: positiv fixture blokerer mod HEAD uden rettelsen og
migrerer med den; to negative cases blokerer fortsat; migration gennemført på restore
af prod-dump, hvorefter 149a's ægte rehearsal gav 1/591/591/591 med nul kanonisk delta.

**#156 (fase-pakke-afstemning): fund.** Runbookens bundle-sti var opdigtet, og
auditorens receipt-skemaer (`daa-evidence-phase-receipt-*-v1`) er yngre end de
kørsler, de skal beskrive; ingen historisk apply-kvittering bærer dem, og C3
manglede som bidrag. Valgt vej: adaptere bindes til de faktiske manifester og
apply-JSON'er med tilstanden `afterdocumented`, C3-adapter tilføjes, derefter
ét autoriseret læse-kun prod-snapshot og én afstemning. INCOMPLETE/DRIFT er en
lukning med restpunkt, ikke anledning til nye adaptere.

**149b-spec skrevet af PM-rollen (2026-09-03, sen aften) — to valg kræver projektejerens
kvittering før prod-GO** (`docs/superpowers/specs/2026-09-03-2018-20-fase-b-legacy-migration-design.md`):
**(A) Identitet uden placement-kæde.** #152 §6.1(9) beregner »entydig identitetsmængde«
gennem record-placement → persona-placement → persona-identitet. Placement kræver en
`header`-observation (`EVIDENCE_PLACEMENT_HEADER_REQUIRED`); ingen udgave har dem, og prod
har 0 placements — kæden er ubrugt uden for tests og er roadmap-trin 5 (#150/#151). 149b
skriver derfor persona + mention + accepteret identitet med `person_external_id` som evidens
(egen ledger, som #166 kræver), men ingen placements. Bindingens autoritet bliver
`existing_exact_binding` — samme som 1939's 550 bindinger. Kendt pris: når #150/#151
bagudfylder placements, bliver publiceringerne `stale_published` og skal revalideres; det
gælder 1939 i samme grad, så udgaverne forbliver symmetriske. Fravalgt: at bygge
placement-kæden for 2018-20 alene (omprioriterer roadmappen, giver asymmetri).
**(B) Reversal.** Per narrativ gennem #152's dedikerede reversal, udvidet med en
`legacy_migrated`-gren gatet på at record-bindingen allerede er trukket tilbage
(published → draft → withdrawn → ledger tilbage til grandfathered). Batch-reversal =
per-narrativ reversals i omvendt rækkefølge under én autorisation; `red_reverse_reimport`
afviser fortsat (som 149a). Fravalgt: kun restore (for grov, når offentlig synlighed
ændres) og en ny hel-batch-RPC (ny mekanik uden for #152's kontrakt).
**Målt grundlag** (dump 2026-08-21): 544 ikke-levende / 47 levende / 0 NULL; 4 tekstulige
(3 ikke-levende, 1 levende) → forventet 541 `bound_published`, 46 `bound_draft`,
4 `unresolved_text`, 0 `unresolved_identity` (0,7 % < 10 %-stopgrænsen).

**KVITTERET af projektejeren 2026-09-04: valg A og valg B.** (A) Identiteten record ↔ person
for 2018-20 indlæses som accepteret persona-identitet med `person_external_id` som evidens,
uden placement-kæde; bindingens autoritet er `existing_exact_binding` som for 1939's 550
bindinger, og begge udgaver revalideres samlet, når #150/#151 leverer placements. (B)
Fortrydelse sker pr. narrativ gennem #152's dedikerede reversal (reverse published → discard
draft → reverse legacy_migrated); fuld fortrydelse er endelig for narrativet, batch-fortrydelse
er per-narrativ trin under én autorisation. Projektejeren godkendte samtidig merge af PR #167
og prod-rækkefølgen #152-cutover → #153 (m. guard-rettelse) → 149a → 149b som én samlet
prod-dag med tre GO'er.

**149b, leverance 1 implementeret (2026-09-04) — to præciseringer af valg B og én #152-rettelse.**
(1) Fortryd-kæden er »reverse published → discard draft → reverse legacy_migrated«, ikke
»reverse published → reverse draft_created«: #152's reversal appender til samme stream, så
`draft_created` er ikke seneste event efter første fortrydelse (bekræftet empirisk). (2) Fuld
fortrydelse er endelig for narrativet: `narrative_record_publication.narrative_id` er UNIQUE og
writeren afviser enhver eksisterende binding; genmigrering kræver en ny beslutning. (3) #152's
læsefunktioner rettes i 149b: `person_daa_narrative_publication_allowed` så kun aktive bindinger
(`draft`/`published`) blokerer legacy-grenen, og record-grenene i `public_person_bio_source_versions(_v2)`
kræver `binding.status='published'` — ellers forsvandt et fuldt fortrudt grandfathered narrativ
fra den offentlige flade (målt), og étlinje-rettelsen alene ville give en dublet. Kombinationen
(withdrawn binding + grandfathered ledger) findes først med 149b. Kvittering: indgår i valg B's
kvittering før prod-GO.

**149b: rehearsal gennemført (2026-09-04) med de forventede tal** (541
`bound_published`, 46 `bound_draft`, 4 `unresolved_text`, 0
`unresolved_identity`; se `docs/evidensbaseret-genimport/legacy-migration-149b-rehearsal.md`).
Batch-status forbliver `finalized` efter batch-reversal — reversal-`reimport_event`
er markøren, fordi `red_begin_reimport`s replay-opslag filtrerer på `finalized`,
ikke på batchens tilstand efter reversal. Valg A og valg B afventer fortsat
projektejerens kvittering før prod-GO.

## BESLUTTET: #152's målte overgangsomkostning og sikkerhedsminimum (2026-08-29)

Et eksternt read-only review af den reviderede #152-spec rapporterede et
produktionssnapshot med 563 eksisterende publication-bindinger, 591 ubundne
2018-20-personnarrativer og kun 8 accepterede `source_persona_identity`-rækker.
Tallene skal genmåles ved en senere production-gate, men konsekvensen er
arkitektonisk allerede klar: eksisterende eksakte bindinger kan fortsætte,
mens hovedparten af nye bindinger og alle direkte DAA-loaderkørsler fryses
fail-closed efter cutover, indtil senere roadmapmål leverer den generaliserede
writer, recordproveniens og fælles identitetsvej.

Append-only publication-events gør også den eksisterende åbne
tombstone-/retentionsbeslutning konkret: `red_slet_person` må efter #152 ikke
slette en projektion og ødelægge eller efterlade inkonsistent historik. Indtil
den permanente beslutning er truffet, afviser den derfor personer med
publication-events tidligt; den granulære withdrawal dækker offentlig
nedtagning af den enkelte biografi.

Designspecifikationen er revideret, så denne omkostning ikke er skjult. Den
tilføjer samtidig et nødvendigt sikkerhedsminimum: én grandfathered
legacy-biografi kan tages ned gennem en særskilt, append-only og reversibel
legacy-withdrawal uden at skjule hele personen eller gøre legacy-teksten
redigerbar.

Projektejeren godkendte 2026-08-29 både denne målte overgangsomkostning som
designpræmis og den midlertidige fail-closed blokering af `red_slet_person` for
personer med publication-events. Godkendelsen autoriserer implementeringsplanen,
men hverken kodearbejde eller production cutover. Før production-GO skal den
friske bestand genmåles; væsentlig afvigelse fra den godkendte konsekvens kræver
ny projektejerbeslutning.

## BESLUTTET: #152 bruger privat recordbinding, append-only publication-versioner og stabil offentlig record-reference (2026-08-29)

Projektejeren har valgt og efter tværgående DAA-arkitekturgennemgang bedt om
revision af
[designspecifikationen](superpowers/specs/2026-08-29-narrative-source-record-key-design.md).

Følgende er den gældende retning for person/DAA-narrativer:

1. `private.narrative_record_publication` forbliver den aktuelle binding mellem
   narrativ og source record. Der tilføjes ikke en privat
   `source_record_id`-kolonne til den offentligt læsbare narrative-tabel.
2. Redaktionelle RPC'er adresserer recorden med `(source_id, record_key)` og
   resolver den private UUID internt. `record_key` er ikke personidentitet.
3. `private.source_record` får en tilfældig, unik og uforanderlig `public_ref`.
   Den gamle publication-bindings `record_ref` bevares for kompatibilitet, men
   er ikke en stabil source-record-reference og bruges ikke i nye eksterne
   links eller citationer.
4. En editionsneutral append-only `private.narrative_publication_event`
   bevarer hver draft-, publicerings-, revisions-, revalidation-, withdraw- og
   reversalbeslutning med konkret tekst-, occurrence-, rendition-, identity-,
   policy- og tilstandshash. Den mutable binding/narrative-række er kun aktuel
   projektion.
5. En publiceret tekst kan ikke ændres gennem almindelig save. En eksplicit
   `Publicér ændring` opretter en ny publiceret eventversion. Drift i tekst,
   provenance, identity, privacy eller policy gør publiceringen stale og
   fail-closed usynlig, indtil en ny eksplicit revision eller revalidation.
6. Publication-change sets fortrydes kun gennem en dedikeret, append-only
   reversal. Den generiske `red_fortryd_change_set` må ikke fortryde narrative
   uden samtidig at håndtere den private publication-projektion.
7. Offentligt synlige ubundne legacy-narrativer bevares kun gennem et eksakt,
   hash-låst og menneskegodkendt grandfathered manifest. Nye eller driftede
   ubundne rækker er usynlige. Exit er eksplicit record-disposition; 2018-20
   får provenance gennem #153 → #149.
8. Eksisterende eksakte C3-/recordbindinger kan fungere som en kontrolleret
   stående redigeringsautoritet for samme record, narrativ og person, når ingen
   accepted identity peger på en anden person. Der konstrueres ingen identity-
   backfill; legacy-broen får disposition ved #151.
9. Web får den fulde recordredaktør. Mobilen får kun den minimale
   capability-aware, fail-closed klientmigration, der kræves for at lukke den
   gamle writer; det parkerede fulde mobilredaktørspor genåbnes ikke.

Beslutningen erstatter for person/DAA-sporet både 2026-07-03-beslutningens
source-nøgle `(subjekt, source_id)` og 2026-08-22-afsnittets illustrative
`public.narrative.source_record_id`-backfill. De historiske afsnit bevares som
beslutningshistorik, men er ikke implementeringskontrakt for #152.

Udrulningen er additiv forberedelse efterfulgt af ét atomisk write-authority-
cutover med hash-låste baselines, RLS-/ACL-gate, gamle writer-revokes og
contract-version som sidste logiske skridt. Beslutningen giver ikke i sig selv
produktions-GO.

## BESLUTTET: model 2 — lagdelt styringsmodel for evidensbaseret genimport (2026-08-25)

[Designspecifikationen](superpowers/specs/2026-08-25-evidensbaseret-genimport-styringsgrundlag-design.md)
vedtages som model 2: fire autoritative dokumenter med adskilte roller og
myndighed. [Visionen](evidensbaseret-genimport/vision.md) fastlægger det stabile
værdigrundlag, [roadmapet](evidensbaseret-genimport/roadmap.md) den bindende
prioritering, [målarkitekturen](evidensbaseret-genimport/teknisk-maalarkitektur.md)
den stabile tekniske retning og [status](evidensbaseret-genimport/status.md) et
dateret, driftfølsomt snapshot. Status er ikke kilde til stabile værdier eller
til tekniske detaljer, som levende kode og schema har ændret.

Vision og målarkitektur må kun ændres ved projektejerens udtrykkelige
beslutning. Roadmaprækkefølgen må kun ændres gennem en begrundet
beslutningspost. Roadmapet har ét aktivt programmål, og nye planer inden for
scope skal opfylde alle seks adgangskrav i roadmapet.

CI-håndhævelse er bevidst udskudt, indtil den manuelle styringsmodel er
afprøvet. Beslutningen giver ingen produktions-GO og ændrer ikke andre
projektspors styring.

## C3 apply: fire ikke-oplagte valg i apply-kontrakten (2026-08-22)

Truffet under revisionen efter Codex sols adversarial review. Alle fire kunne
være gået den anden vej, og begrundelsen er ikke synlig af koden alene.

**1. Tekstgodkendelsen bindes til `text_bundle_sha256`, ikke til manifestet.**
Finalmanifestet binder databasenavn og system identifier, så et prod-bundet
manifest afvises mod rehearsal-basen og omvendt — der er nødvendigvis **to**
databasebundne artefaktforløb. Havde godkendelsen været bundet til manifestet,
skulle mennesket godkende de samme fem tekstdiffs to gange. *Afvist alternativ:*
lade det ske. Begrundelse for at afvise: den anden godkendelse ville blive en
formalitet, man klikker igennem, og en godkendelse man ikke reelt læser er
værre end ingen. Teksten afhænger af record-verbatim og normaliseringsprofil,
ikke af databasen, så bindingen til en teksthash er den ærlige afgrænsning.
Manifestet binder fortsat bundle-hashen, så tekstændringer stadig invaliderer
alt.

**2. Source-record-eksklusivitet håndhæves deklarativt, ikke kun med låse.**
`narrative_record_publication` har unikhed på `narrative_id` og `record_ref`,
men **ikke** på `source_record_id`. En binding, der ikke findes, kan ikke
`FOR UPDATE`-låses, så to writere kan hver oprette en binding for samme record
og begge committe. *Valgt:* partielt unikt indeks
(`WHERE status IN ('draft','published')`) **plus** delt lås på
`private.source_record`. *Afvist alternativ:* kun låsedisciplin — den beskytter
ikke mod en fremtidig writer, der glemmer låsen, og det er præcis den slags
regression, ingen opdager før den rammer produktion.

**3. `phase` og `operation` holdes ortogonale.** Spec'en foreslog
operationskoder `c3_apply|c3_reversal`. Valgt i stedet: `phase='c3'` +
`operation='apply'|'reversal'` som separate felter. Begrundelse: fasen er et
kontrolleret vokabular, senere faser udvider det med en migration, og
sammensatte koder ville betyde, at hver ny fase fordobler antallet af
operationsværdier. `payload_schema_version` tilføjet, så en senere fase ikke kan
flytte C3-eventets betydning.

**4. `haendelse`-kravet nedskaleret fra regenerering til »kræv sættet tomt«.**
`red_upsert_narrativ` opdaterer kun `narrative`; `haendelse` er en
tekstafhængig envejsprojektion uden regenereringstrigger, så en tekstændring
kan efterlade forældede spans. Måling: `haendelse` har **0 rækker** i hele
prod. Derfor bygges ingen regenerering — previewet måler ID-sættet og kræver
det tomt. Kravet skal genbesøges, hvis hændelsesudtrækket køres (#130). Dette
er anvendelsen af princippet om, at målingen afgør *hvor meget der skal bygges*
— ikke om problemet er reelt.

**Metodisk sidegevinst:** tre af rettelserne lå oprindeligt kun i planens
filkort og noter uden et step, der udførte dem — samme fejltype som
reviewfundet H6. En udførende agent følger tasken, ikke indledningen. Enhver
rettelse skal derfor være et step med sin egen test, ikke en note.

## BESLUTTET: evidensbaseret genimport — retning efter afvigelsesvurderingen (2026-08-22)

Fem uafhængige audits + læse-kun prod-måling + Codex-krydskontrol viste, at
programmet pivoterede ~2026-08-06 uden skriftlig beslutning: det byggede er et
provenance-lag for 1939 (592 records, 559 bindinger) oven på juli-loaderens
data — ikke spec'ens evidensbaserede genimport (fortolkningslag 0 rækker,
2018-20 0 records, placement/membership 0 rækker). Fuld opgørelse:
`docs/superpowers/reviews/2026-08-22-evidensbaseret-genimport-afvigelsesvurdering.md`.

**Tre beslutninger (brugeren, 2026-08-22):**

1. **Fortolkningslaget SKAL fyldes.** Provenance-laget er ikke det færdige
   produkt. Extractor-runner + `proposed`-ingest + vokabular-mapping til
   promotion bygges (#147), med klausulgranularitet som forudsætning (#148).
   Spec §20 er fortsat målet.
2. **2018-20 SKAL have fase A-ækvivalent** (rendition, records, ankre,
   bindinger) uafhængigt af udtræk (#149) — kildeversionerne i UI skal være
   symmetriske. Forudsætter at writeren generaliseres først (#153).
3. **Fase-pakke-modellen er den gældende prod-gate** i stedet for planens
   parallelle DB + samlet cutover: backup (0600+SHA) → restore-rehearsal m.
   byte-identiske baselines → hash-låst manifest → brugergodkendelse → ét
   apply. Kendt svaghed: ingen uafhængig gammel↔ny-sammenligning; kompenseres
   af en »prod = sum af manifester«-afstemning (#156).

**Anti-creep-regler, der følger af beslutningerne:**

- Ingen ny v50-fase (C3-apply, `[NY]`, C1, C2) før narrativ-nøglen (#152) er
  afgjort — C3 må ikke bygges på en model, der skal skiftes.

  **Præcisering 2026-08-22 (efter måling):** reglen blev skrevet på påstanden
  om, at #152 »blokerer« C3. Den påstand var ikke udledt, og målingen viste
  desuden, at der ikke findes nogen unique-constraint på
  `(subjekt, source_id)` — én-pr-udgave bor i `red_upsert_narrativ` og
  læserne, ikke i skemaet. Reglen gælder derfor kun, indtil ét spørgsmål er
  besvaret: **er C3's apply-operationer bindinger eller tekstkirurgi?**
  Bindinger (»pensionér person X, ombind record R til person Y«) er
  fremadkompatible med en senere nøgleændring, og så kan C3 køre først.
  Tekstkirurgi (»føj fragment til 1017's `tekst`, slet 1021's narrativ«)
  skal rulles tilbage af en nøgleændring, og så går #152 først. Afgøres af
  gennemgangen af `2026-08-22-1939-v50-c3-atomisk-apply.md` — ikke af skøn.
  Merge-patologien er til gengæld nu empirisk bekræftet (1017 rummer hele
  record A + starten af record B; 1021 rummer B's hale), så #152's
  berettigelse står, uanset hvordan sekvensen falder ud. Se
  afvigelsesvurderingens §7.6b-c.

  **AFGJORT samme dag — gaten ophæves.** Gennemgangen af
  `specs/2026-08-22-1939-v50-fase-c3-apply-design.md` viser, at C3's fem
  sager er **bindinger, ikke tekstkirurgi**, og dermed fremadkompatible:

  - `TIL`-semantikken kræver, at target-narrativet under lås har
    bindingstilstand `absent` (eller en eksakt draft til samme record), og at
    **ingen anden binding findes for samme source-record** (§Record- og
    publiceringsinvarianter). Hver sag etablerer altså præcis ét
    record ↔ ét narrativ ↔ én person — nøjagtig den invariant, record-nøgling
    ville håndhæve.
  - »Implicit rebind eller withdrawal af eksisterende publiceringer« og »de
    øvrige lowercase-start- eller `[NY]`-sager« er eksplicit **uden for
    scope**. Merge-sagerne (1017/1021, 929/930, 1013/1014, 1791) er parkeret
    og røres ikke; 1017 og 1021 nævnes slet ikke i C3's apply-dokumenter.
  - Teksten skrives ganske vist om, men konvergerer mod netop den tilstand,
    en senere `narrative.source_record_id` ville udtrykke. Backfill efter
    #152 bliver triviel og tabsfri:
    `UPDATE narrative SET source_record_id = pub.source_record_id FROM
    narrative_record_publication pub WHERE pub.narrative_id = narrative.id`.

  **Ny rækkefølge: C3-apply først, #152 derefter.** C3 leverer redaktionel
  værdi nu uden at male os op i et hjørne, og #152 tager bagefter præcis de
  sager, C3 måtte parkere — de bliver først *udtrykkelige* med en
  record-nøglet model i stedet for at kræve tekstkirurgi. Rækkefølgen for
  resten er uændret: #153 (generalisér writer) før #149 (2018-20 fase A).

  Forbehold: verifikationen hviler på designets invarianter og dets
  menneskelige før/efter-tekstgodkendelse, ikke på en optælling af de fem
  konkrete personer — beslutnings-JSON'en ligger i gitignoreret `work/`.
- Ingen ny plan uden henvisning til et §7-punkt i afvigelsesvurderingen eller
  et af issues #147-#158.
- Ingen prod-skrivning uden committet GO-pakke.
- Spor H (heraldik) og M (mobil redaktør) er parkeret, ikke glemt; de får
  ingen issues, før kernen (#147-#150) står.

Øvrige issues fra vurderingen: #151 (én identitetsvej), #154 (global REVOKE
EXECUTE), #155 (DB-hærdning), #157 (dokumentationsdrift), #158 (1939 v50
lukning).

## LUKKET 2026-11-21: hvor langt er bio-udtrækket nået? (2026-08-20)

> **Lukket 2026-11-21 (#423):** det åbne spørgsmål, om hændelsesudtrækket skal køres nu, er afgjort. Det er #130,
> og det køres, når review 37's A2+Y3 (PR #418) er i prod og efterkontrolleret som anon (posten 2026-11-21 øverst).
> Fakta-visningen, som spørgsmålet hang sammen med, er løst (se »strukturerede fakta er usynlige« nedenfor).

Målt mod prod, så spørgsmålet »har vi udtrukket de ekstra bio-oplysninger?«
kan besvares med tal frem for indtryk.

**Rygraden er bredt dækket.** 7.197 fakta på 15 typer:

| Mål | Antal | Af 1.811 |
|---|---:|---:|
| Har mindst ét faktum ud over navn | 1.473 | 81 % |
| Har fødsels- eller dødsdato | 1.335 | 74 % |
| Har narrativ | 1.167 | 64 % |
| Har gods (`relation`→`estate`) | 308 | 17 % |
| Har embede (`relation`→`organisation`) | **150** | **8 %** |
| Har kun navn og intet andet | 263 | 15 % |

Typefordeling: navn 1.815 · død 1.137 · fødsel 1.104 · forældrefamilie 922 ·
titel 806 · begravelse 325 · dåb 293 · dekoration 131 · floruit 105 ·
dødsårsag 21 · klosterindgang 8 · tilnavn 5 · forældre_ukendt 4 · overhoved 4 ·
adling 4.

**Det rige lag er derimod aldrig kørt.** `haendelse`-tabellen indeholder
**0 rækker**. Hændelsesudtrækket (`/daa-haendelser`) blev parkeret som issue
#130 til efter genimporten — og genimporten er nu nået til fase D2/C0. Det er
her de daterede begivenheder fra prosaen skulle blive struktur: udnævnelser,
slag, rejser, godskøb, studier.

**Størrelsesordenen af det uudnyttede:** 1939-narrativerne alene er 166.518
tegn prosa fordelt på 576 biografier. Til sammenligning er kun 150 personer
knyttet til et embede, selv om embedsroller optræder tæt i teksten
(amtmand 34, kaptajn 14, gehejmeråd 11, landråd 12 …). Rygraden er udtrukket;
karriereforløbene ligger stadig i prosaen.

**Ikke besluttet:** om hændelsesudtrækket skal køres nu, hvor genimporten har
stabiliseret teksten. Det er forudsætningen for både det levende feed og for
at persondetaljen kan vise mere end leveår — jf. »strukturerede fakta er
usynlige i fladen« nedenfor. De to hænger sammen: der er ingen grund til at
udtrække mere, før der er et sted at vise det, og ingen grund til at bygge
visningen, hvis den kun kan vise fødsel og død.

## UDFØRT: C0-efterkørslen kørt i prod 2026-08-21 — 1017 flyttet til C3 (2026-08-20)

Afgjort ved måling, ikke ræsonnement. Fuld dokumentation i
`docs/superpowers/reviews/1939-v50-fase-c0-efterkoersel-afklaringer.md`.

**Person 1017 hører ikke til C0.** Koblingen ville fjerne afsnit B) (149 tegn),
og fragmentet findes ikke ordret nogen steder i korpus. Længste delvise match
er 57 tegn — og det match *er* person **1021's samlede narrativ**, som begynder
midt i det orddelte »Revent- low«. 1021 er altså ikke en post, men halen af
1017's afsnit B). C0's antagelse om at B)-delen »følger med i C3« holder kun
for de sidste 57 tegn; de første ~92 ville forsvinde. **Den rigtige rettelse er
en C3-sammenlægning af 1021 ind i 1017's afsnit B).** Den, der scoper C3, skal
kende dette.

**Person 1297 bliver i batchen.** Det fjernede er »Børn: Ottende Slægtled IIl.«
— en trykt krydshenvisning, samme klasse som de 73 sidemarkører og 499
søskende-ordenstal, fase B allerede fjernede.

**963/967's synligheds-spørgsmål er ikke reelt.** `private` er ikke eksponeret
gennem API'et, `anon` har nul grants på `narrative_record_publication` og får
»permission denied for schema private«, og ser 0 af de 7 staged personer og 0
af deres narrativer. Rækkefølgen mellem »bind record« og »publicér person« er
derfor ligegyldig for synligheden.

**Status 2026-08-21: UDFØRT.** De ni koblinger er skrevet til prod (`change_set 965`, bindinger 550 → 559). Se changelog. 1017/1021 er stadig åben og hører til C3. Det oprindelige forbehold nedenfor er indfriet ved at bygge en dedikeret writer med en gate-kæde stærkere end D2's:
`narrative_record_publication` står ikke i `version_pk_registry`, så en forkert
kobling kan ikke fortrydes — dumpen er eneste udvej. Gate-kæden skal være
stærkere end D2's, og fasen erstatter narrativtekst frem for at sætte et flag.
Det kræver egen spec.

## LUKKET 2026-11-21: 1021 er ikke enestående — 12 narrativer begynder midt i en sætning (2026-08-20)

> **Lukket 2026-11-21 (#423), videreført — ikke løst:** klassifikationen og reparationen af de 12 kandidater er
> issue #162 (parkeret under #158). Posten her lukkes som dokumentation; arbejdskøen er #162.

Scannet over alle 576 1939-narrativer for 1021's signatur (teksten begynder med
lille bogstav = fortsættelse af noget afskåret):

```
 929 (302 tegn)   930 (302 tegn)   956 (433)   977 (79)   1013 (127)
1014 (127)       1021 (57)        1308 (110)  1413 (191) 1771 (58)
1772 (66)        1791 (1439)
```

To iøjnefaldende mønstre: **929/930 og 1013/1014 er par med byte-identisk
tekst** — altså både afskårne *og* duplikerede. Og fem af de tolv (929, 930,
977, 1013, 1014) står på C0's uafklarede-liste, mens 1014 desuden er en af de
7 staged.

Ingen narrativer *ender* på en bindestreg, så modstykkerne er enten allerede
afkortet eller ligger i en anden post, som 1021's gør hos 1017.

**Dette er ikke fikset — kun talt.** Tallet er relevant, fordi det antyder
C3's reelle størrelse: grænsefejlene er en klasse på mindst 12, ikke et
enkelttilfælde.

## LUKKET 2026-11-21: strukturerede fakta er usynlige i fladen (2026-08-20)

> **Lukket 2026-11-21 (#423):** løst. Læserfladen viser personens fakta med kilde siden B11 (i prod 2026-10-29,
> `status.md`: »Læserflade: fakta med kildehenvisning«) og med udgave og trykt side siden 6e-1/6e-2 (2026-11-12/14).

**Fundet under D2's web-verifikation.** Persondetaljen viser aldrig en
fakta-liste. `fetchPersonDetail` (`web/src/data/public.ts:171`) henter
narrativ, embeder, godser, medier og evt. kilder — den forespørger **ikke**
`fact`. De eneste fakta, der når skærmen, er:

- `p.years` — leveårene som lille monospace under navnet (`DetailPanel.tsx:88`),
  bygget af cache-kolonnerne `visning_foedt`/`visning_doed`
- `p.title` — titel som badge (`DetailPanel.tsx:96`)

Fødsel, dåb, død, navneformer og alt andet står i basen med afklarede
konklusioner, men har ingen vej til brugeren. Verificeret hele kæden ned for
person 1651 og 1268: fakta findes, konklusioner er `afklaret`, cachen er
udfyldt, `anon` får dem udleveret, og `getAll` paginerer korrekt. Der er
**ingen fejl** — visningen findes bare ikke.

**Hvorfor det først falder i øjnene nu:** fase D2 publicerede 21 gift-ind-
stubbe uden narrativ. Deres sider består af navn + leveår og intet andet, så
det tomrum, der hidtil var skjult bag lange biografier, blev synligt.

Det er en spænding mod invariant 6: prosaen bevares ordret *og* rygraden
udtrækkes selektivt — men kun prosaen vises. For en person uden prosa er der
derfor intet at se, selv om rygraden er der.

**Ikke besluttet:** om persondetaljen skal have en fakta-sektion, og i så fald
om den skal vise konklusionen alene eller også påstand/kilde (evidenskæden).
Redaktionsfladen viser allerede fakta; læserfladen gør ikke.

## LUKKET 2026-11-21: 16 tomme unioner i prod (2026-08-20)

> **Lukket 2026-11-21 (#423), videreført — ikke løst:** auditten og valget mellem oprydning og loader-guard er
> issue #163 (parkeret under #158). De gamle loadere er frosset siden kontrakt v2 (B5, 2026-10-27), så der kommer
> ingen reload, der kan genskabe dem, mens auditten venter.

Målt under D2's efterkontrol: 16 af 682 familier har **præcis én partner og
nul børn** — altså et registreret ægteskab uden nogen at være gift med.

```
familie 396→977 · 715→931 · 717→995 · 718→996 · 719→998 · 720→1025
        721→1040 · 723→1112 · 724→1136 · 725→1148 · 726→1198 · 727→1220
        728→1291 · 729→1356 · 730→1367 · 731→1403
```

To ting gør dem mistænkelige frem for blot ufuldstændige:

1. **Familie-id 715–731 er en næsten sammenhængende blok.** Det peger på én
   loader-kørsel, ikke på spredte redaktionelle fejl. Det passer med den
   udestående loader-guard (`navn ≠ ref`), som ellers genskaber
   spøgelses-unioner ved reload — samme klasse som oprydningen i change_sets 3-7.
2. **977, 1220 og 1291 står på C0's uafklarede-liste**, så der er overlap med
   et spor, der allerede er åbent.

**Ingen af fase D2's 21 sidder i en tom union**, og alle 16 fandtes før D2.
Fasen har hverken skabt eller forværret dem. Men de vises formentlig som
"ægteskab" i fladen, og person 996 er en af dem — netop den person, D2's
nye ægtefælle 1487 blev koblet til.

**Ikke besluttet:** om de skal ryddes, eller om loader-guarden skal komme
først, så oprydningen ikke bliver gjort om ved næste reload.

## RETTET OG DEPLOYET: `red_slet_person` var brudt for alle 551 narrativ-bundne personer (2026-08-20)

**Symptom:** `red_slet_person(p_person_id)` fejler med

```
update or delete on table "narrative" violates foreign key constraint
"narrative_record_publication_narrative_id_fkey"
```

for enhver person, hvis 1939-narrativ har en binding i
`private.narrative_record_publication`. Det er **alle 551**, fase B bandt —
altså hovedparten af 1939-bestanden. Redaktørfladens slet-knap vil fejle på
dem alle.

**Årsag:** funktionen er ældre end bindingstabellen (som kom med v50-arbejdet
i august) og kender den ikke. Dens sletteorden går
citation → assertion → fact/relation → narrative → person, og FK'en fra
`narrative_record_publication.narrative_id` blokerer narrativ-sletningen.
`red_slet_person_preview` er tilsvarende ufuldstændig: den rapporterer fakta
og relationer, men hverken narrativer eller bindinger.

**Opdaget** da person 975 skulle pensioneres (2026-08-20). Dér blev det løst
ved at slette bindingen først i samme transaktion — en engangsomgåelse, ikke
en rettelse.

**Rettelse (skrevet 2026-08-20, IKKE kørt mod nogen base):** begge funktioner
er genudgivet som en ny blok i bunden af `db-migrations.sql` og opdateret i
`schema.sql`. De tidligere blokke (linje 451 og 1714) står urørt som historik —
det er husets konvention i en replayet migrationsfil, og den sidste definition
vinder. `red_slet_person` fjerner nu bindingerne før narrativerne.

Gennemgangen fandt **to blokerende fremmednøgler mere**, som noten ovenfor ikke
kendte: `person_slaegt_membership` og `person_lineage_membership` har begge
`person_id NOT NULL` uden `ON DELETE CASCADE`. De ryddes nu i samme omgang.

`red_slet_person_preview` returnerer nu også `antal_narrativer`,
`antal_bindinger` og `antal_medlemskaber`, og begge slet-flader (web
`Redaktion.tsx`, mobil `SletBekraeftSheet.tsx`) viser tallene — ellers var
udvidelsen usynlig for redaktøren.

**Fælde værd at huske:** begge funktioner er `SECURITY DEFINER` med
`SET search_path=public`, så `private.`-tabeller **skal** skema-kvalificeres.
Uden præfikset fejler funktionen ved *deploy* med »relation does not exist«,
ikke ved kørsel.

**Status:** deployet til prod 2026-08-20 efter backup. Alle tre nye
db-verify-blokke bestod, og sletningen er verificeret på ægte data (person 924
med kildebinding, i en rullet-tilbage transaktion). Eneste udestående er
`get_advisors(security)`, som kræver dashboard-adgang — en SQL-lint for
`search_path` på SECURITY DEFINER-funktioner gav 0 fund.

**Bemærk om semantikken:** bindingen siger »dette narrativ stammer fra denne
kilderecord«. Når narrativet slettes, er udsagnet meningsløst, så bindingen
skal med. `private.source_record` skal derimod **aldrig** røres af en
person-sletning — registreringen af, at teksten står på siden, er stadig sand.

---

## LUKKET 2026-11-21: hvad skal en person-sletning gøre ved `source_persona_identity`? (2026-08-20)

> **Lukket 2026-11-21 (#423):** afgjort 2026-11-14 i »fuld sletning af en personprofil uden rest« (hård sletning,
> imod anbefalingen her; bogens lag med source records og personas bevares). I prod siden 2026-11-18.

**Spørgsmålet dukkede op** under rettelsen af `red_slet_person` ovenfor.
`private.source_persona_identity` og `private.source_persona_identity_event`
har begge `canonical_person_id` med fremmednøgle mod `person(id)` og **uden**
`ON DELETE`. De blokerer altså en sletning på præcis samme måde som
bindingstabellen gjorde — men de er bevidst **ikke** rørt af rettelsen.

**Hvorfor ikke:** en source persona er bogens beskrivelse af en person — en
påstand fra kilden, ikke et faktum om vores kanoniske person. At slette den,
fordi vi sletter personen, er samme kategorifejl som at slette
`private.source_record` (invariant 1: påstande overskrives aldrig).
`_event`-tabellen er desuden et append-only beslutningsspor.

Nulstilling er heller ikke en udvej: `source_persona_identity_target_check`
kræver at `canonical_person_id IS NOT NULL` præcis når
`decision_status='accepted'`. Man kan altså ikke nulstille feltet uden samtidig
at flytte beslutningen til fx `superseded` — og *det* er en redaktionel
afgørelse (»denne identifikation gælder ikke længere«), ikke en teknisk
oprydning der hører hjemme i en slette-rutine.

**Konsekvens indtil videre:** sletning af en person, som har en *accepteret*
persona-identifikation, vil stadig fejle på fremmednøglen. Det rammer ikke de
551 (de blokerede på bindingen), men skal afklares før persona-materialiseringen
bruges bredt.

**Rettelse efter review (Codex sol, 2026-08-20):** forslag (a) — »supersede og
tillad så sletning« — **virker ikke**. `source_persona_identity_event` er
append-only (kun en `BEFORE INSERT`-trigger, ingen UPDATE/DELETE-sti), og hver
historisk event bærer sin egen `canonical_person_id` med fremmednøgle mod
`person`. En ny `superseded`-event fjerner altså ikke den gamle accepterede
events reference. Konsekvensen er skarpere end først noteret: **har en person
én gang været mål for en accepteret identitetsbeslutning, kan den aldrig
hard-slettes** — uanset hvad `red_slet_person` gør. Det er en egenskab ved
v50'ens auditdesign, ikke en fejl i slette-rutinen.

**Valgmuligheder, revideret:** (b) lade `red_slet_person` afvise tidligt med en
forståelig domænefejl (»personen har en accepteret kilde-identifikation — træk
den tilbage først«) i stedet for en rå FK-fejl. Det er ærligt og billigt, men
løser ikke det underliggende. (c) soft-delete/tombstone af kanoniske personer,
så identitetshistorikken kan pege på et bevaret id. (d) et auditdesign hvor
historiske person-id'er bevares uden blokerende fremmednøgle.

**Dette er et arkitekturvalg, ikke en oprydning** — (c) og (d) ændrer hvad
»slet en person« overhovedet betyder i modellen, og bør besluttes bevidst.

**Status:** (b) er implementeret — `red_slet_person` afviser nu tidligt med
`PERSON_HAR_KILDEIDENTITET` i stedet for at lade en rå FK-violation slippe ud
midt i en halvt udført sletning. Det er en ærlig fejlbesked, ikke en løsning.

Gaten fyrer **præcis** når fremmednøglen alligevel ville blokere, så den gør
ingen sletning umulig, der før var mulig. Men den rejser et spørgsmål, som ikke
kan besvares uden et opslag i basen: **hvor stor en del af de 551 narrativ-bundne
er også persona-bundne?** De er i så fald fortsat ikke-slettelige — ikke på grund
af bindingen, som nu er rettet, men på grund af det uforanderlige beslutningsspor.
V50-materialiseringen skrev `identity_status: "accepted"`, og cutover-kontrollen
omfattede personae, så overlappet er sandsynligt, men ikke målt.

Kør dette mod prod for at afgøre, hvor meget rettelsen faktisk frigør:

```sql
SELECT
  count(*)                                              AS narrativ_bundne_personer,
  count(*) FILTER (WHERE EXISTS (
    SELECT 1 FROM private.source_persona_identity_event e
     WHERE e.canonical_person_id = nb.person_id))       AS blokeret_af_kildeidentitet
FROM (
  SELECT DISTINCT n.subjekt_id AS person_id
    FROM public.narrative n
    JOIN private.narrative_record_publication p ON p.narrative_id = n.id
   WHERE n.subjekt_type = 'person'
) nb;
```

**MÅLT mod prod 2026-08-20 (read-only):**

| | |
|---|---:|
| narrativ-bundne personer | **550** |
| heraf blokeret af kilde-identitet | **8** |

550 og ikke 551, fordi person 975 blev slettet samme morgen — tallet stemmer med
den kendte historik. **Rettelsen frigør altså 542 af 550.** De 8 er dem fra
v50-cutoveren, hvis integritetskontrol netop omfattede personae.

**Konsekvens for tombstone-valget:** det haster ikke. Det angår 8 personer, ikke
hovedparten af bestanden, og hard delete med dokumenteret forbehold er derfor et
holdbart valg indtil videre. Bemærk dog at tallet vokser, efterhånden som flere
identitetsbeslutninger accepteres — det er ikke et engangstal, og det bør måles
igen før den næste udgave lægges ind.

**Anbefaling fra arkitekturvurdering (fable, 2026-08-20): vælg (c), i varianten
tombstone + udtømning.** `red_slet_person` ville da tømme alt det, den allerede
sletter (fakta, evidenskæde, narrativer, bindinger, medlemskaber, external ids,
`visning_*`), men bevare den nøgne person-række med et eksplicit slettet-state,
så `canonical_person_id`-fremmednøglerne forbliver gyldige. Begrundelsen ligger
i modellens egne invarianter: personen er reelt en *konklusion*
(`datamodel-oversigt.md`), og rettelse sker ved ny tilstand ovenpå — aldrig ved
destruktion (invariant 1). Hard delete er anomalien i denne model, ikke normen.
Huset praktiserer i forvejen tombstones: 1939-reversal sletter ikke personer,
den sætter `staged=true, status='reimport_1939_reversed'`.

GDPR (invariant 8) taler ikke imod: en udtømt tombstone er et nøgent surrogat-id
uden persondata. Den reelle eksponering ved en sletteanmodning ligger i
`private.source_persona`/`source_record` — bogens egen tekst — og den består
uanset om person-rækken slettes hårdt. Hard delete ville altså ikke have løst
det GDPR-problem, tombstonen får skylden for.

**Vigtigste indvending mod (c):** tombstones skal ekskluderes konsistent i
*alle* læseflader — RLS, anon-RPC'er, finderen, `samme_som`-collapse, tællinger.
Én overset gate genopliver en »slettet« person offentligt. `staged` kan ikke
genbruges (det betyder kuratering, ikke sletning), så det kræver et nyt,
distinkt state plus en audit af samtlige læsestier og lockstep-opdatering af
web og mobil. **Beslutningen er ikke truffet — den afventer brugeren.**

---

## Hændelses-ankre: subjekt/objekt-asymmetrien (2026-08-20)

`red_slet_person` samler relationer hvor personen er **subjekt eller objekt**,
mens hændelses-loaderen (`load_haendelser.R`) forankrer hændelser efter
**subjekt alene**. En relation Q→P kan derfor bære en hændelse under *Q's*
narrativ, som ikke cascade-slettes når P's narrativer forsvinder — og
`haendelse.relation_id` har fremmednøgle uden `ON DELETE`. Sletningen af P ville
strande på Q's hændelse.

**Løsning:** ankeret løsnes (`SET NULL`) i stedet for at slette en anden persons
hændelse. Hændelseslaget er per design regenererbart, og begge kolonner er
allerede `skip_cols` i versioneringen, så en nulstilling er konsistent med
husets eget valg om ikke at versionere dem.

`haendelse.fact_id` tages med for symmetri, men den sti er **ikke** påvist:
loaderen filtrerer fakta til narrativets egen person, så et krydsanker kan i dag
ikke opstå. Det er billig forsikring mod en fremtidig writer, ikke en rettelse
af en kendt fejl.

---

## Narrativ-bindingens tab ved fortryd er publicerings-tilstand, ikke evidens (2026-08-20)

`private.narrative_record_publication` kan ikke registreres i
`version_pk_registry`: registret er nøglet på skemaløst `tabel TEXT`,
trigger-loopet bruger `%I` uden skema, og `_version_pk_where` slår kolonner op
med `table_schema='public'` hårdkodet. Sletning af en binding giver derfor ingen
`change_event` og kan ikke fortrydes.

**Vurdering:** koblingen narrativ→kilderecord er *funktionelt* rekonstruerbar for
1939-flowets rækker — labels dannes efter en deterministisk konvention, og
`record_key` er unik pr. kilde. Reelt tabt er derimod `record_ref` (en
`gen_random_uuid()`, UNIQUE og uforanderlig — en genopbygget binding ville mønte
en **ny** offentlig identitet), `published_at`, og de frit kalder-leverede labels
på den manuelle publiceringssti.

**Det er ikke tabt evidens** i invariant 1's forstand: evidensen er
`private.source_record`, som aldrig røres. Det er tabt *publicerings-tilstand*.
Alvoren i dag er lav — `record_ref` eksponeres for `anon` via
`public_person_bio_source_versions`, men ingen konsument fastholder den (kun
listenøgle og sorterings-tiebreak i web/mobil). Alvoren bliver reel, hvis
`record_ref` nogensinde bruges som citérbar reference udadtil — hvilket er
præcis, hvad den er designet til. **Bør genbesøges før den bruges eksternt.**

---

---

## Fase C1 udskudt: værdien udløses først af den anden udgave (2026-08-19)

**Beslutning:** C1 (promovering af 1.078 literal fakta + 212 ægteskaber til
det private fortolkningslag) bygges ikke nu. Fase D tages i stedet.

**Hvad målingen viste.** Programplanen kaldte C1 »mekanisk: manifest + writer
efter fase A-mønstret«. Tre tal modsiger det:

- `private.interpretation` og `private.interpretation_promotion` er **tomme**
  (0 rækker). Der er intet at promovere; fortolkningerne skal først skabes.
- Promotion-reglerne dækker **979 af 1.078** fakta (fødsel/titel/død). Dåb (50)
  og begravelse (49) mangler regler; alle **212 ægteskaber** mangler en
  regelklasse, fordi de fem eksisterende regler er `person.*`-prædikater mod
  `assertion`, mens et ægteskab er en relation.
- Fakta er **allerede kildebundne**: 3.211 citations mod DAA 1939, alle med
  `assertion_id`, fordelt på 87 sider. De 1.233 uden `citat_tekst` er
  hovedsagelig `forældrefamilie` (356, en relation uden naturligt citat) og
  `navn` (337, hvor citatet ville gentage værdien). Indholdsfakta — fødsel,
  død, titel, vielse — har citat i 366-369 tilfælde og mangler kun i 80-93.

**Hvad der reelt mangler** er koblingen fra faktum til den granulære
`source_record` (posten på siden), som narrativerne fik i fase A og B. Én side
rummer flere personer, så »DAA 1939, s. 574« er grovere end »posten om
Ferdinand, s. 574-575«. Det betyder lidt for én udgave og meget når 2018-20
skal stilles op mod 1939.

**Hvorfor udskydelsen ikke koster noget.** Fase A's 592 source records ligger
allerede uforanderligt i prod. Fakta kan bindes til dem når som helst —
rækkefølgen er fri. Det omvendte gælder ikke: bygger vi regelklassen for
ægteskaber nu, låser vi et design **før** vi har set 2018-20's ægteskabsdata.
Døren lukker sig af at gå i gang, ikke af at vente.

**Hvis C1 alligevel skal give noget nu:** det billigste med reel effekt er at
udfylde de 80-93 manglende citater på fødsel og død — de tal folk læser efter
— uden at røre fortolkningslaget og uden DDL.

---

## Grænsekontrollen som redigerbar tekst: tre valg der bærer resten (2026-08-09/10)

**Annoteringssyntaksen må ikke dele tegn med det, den annoterer.** Kildeteksten
indeholder allerede 86 `### PAGE nnnn ###`-linjer, så fladens egne markører fik `===`.
Havde begge brugt `###`, ville integritetskontrollens strip fjerne bogens egne linjer
sammen med vores — og en sletning i kilden kunne passere ubemærket. Reglen er derfor
skarp: `===` er fladens, `###` er bogens, og strip matcher eksakte navngivne mønstre,
aldrig et catch-all.

**Tavshed er godkendelse for den enkelte skæring — men ikke for en side.**
Brugervalgt: en urørt markør er en accepteret skæring (446 klik ville flytte den
gamle arbejdsbyrde ind i en ny flade). Eksporten registrerer derfor *ændringen* mod
det forudsatte sæt, ikke en dom pr. grænse. Men "antal manglende sider" kan kun være
ærligt, hvis noget markerer en side som set, så sidevisningen fik en kvittering pr.
side: 86 klik, ikke 446 domme. Kvitteringen er deaktiveret mens siden har en fejl.
*Fravalgt:* auto-besøgt (et hurtigt gennemblad ville tælle som en gennemgang).

**Identitet skal være entydig, ikke bare trykt.** Sidefremskridtet blev først nøglet
på det trykte PDF-sidetal — men bogens to sidste sider bærer begge tallet 598, så to
sider delte én plads: 86/86 var uopnåeligt, og kvittering for den ene fik den anden
til at fremstå gennemgået. Nøglen er nu kildesiden (1-86). Samme mønster som
lokal_id-valget 2026-07-30: alt beregnet eller genbrugt taber, kun entydige etiketter
står fast. Gamle eksporter oversættes fail-closed — et tvetydigt tal markerer ingen
side, fordi et gæt ville påstå at en uset side var gennemgået.

**Fladen giver review-/fil-GO, ikke materialisering.** Grænsen fra 2026-08-08 står:
afløsning af accepteret evidens kræver en selvstændig, autoriseret operation. Runde 2
— hvem der ejer hvilket stykke — er bevidst adskilt fra runde 1, så "hvor brydes
teksten" (afgøres af teksten selv) ikke blandes med "hvem er det" (kræver bogens numre).

## Menneskevalg: approval er identitetsankeret; råbroen er valgfri (2026-08-06)

**Besluttet:** Et valideret menneskevalg bindes til det eksakte, hash-fastlåste
Calamari-span med `approval.kind = human_approved_span_v1`. En invariant
Calamari↔rå-OCR-occurrence-bro registreres, når den findes entydigt, men er ikke
et krav for et menneskegodkendt valg: mennesket har allerede truffet
identitetsafgørelsen, og råbroen tilføjer redundant proveniens. Automatiske
afgørelser beholder kravet om dual-rendition-evidens. Globale krav om entydigt
ejerskab, kandidat-id-injektivitet og ikke-overlappende spans er uændrede.

**Evidence- og GO-grænse:** Adapteren kræver et komplet source-bundet
base-evidence-bundle og erstatter kun samme evidensfrie baseline-key med en
valideret human-entry. Task-5-filen `{decisions, audit_results}` og dette composed
bundle joines i `prepare_review_queue_1939.py`. Der findes ingen approval-capable
privat coverage-materializer; workflowet stopper ved review-/fil-GO. En senere
materialisering kræver selvstændigt design, godkendelse og replay.

**Udskudt backlog:** Slutarkets store occurrence på side 597–598 resegmenteres
ikke nu. Approval-stien gør den manglende invariante råbro ikke-blokerende, mens en
resegmentering ville ændre occurrence-identiteter og alignment på tværs af de
fastlåste artefakter uden at tilføje identitetssikkerhed til de allerede
menneskegodkendte valg. Arbejdet genåbnes kun, hvis senere automatisk behandling
kræver finere occurrence-grænser.

## Hvad der bevidst IKKE blev et link (2026-08-01)

**Besluttet ved link-konverteringen af web-fladen.** Reglen er "ingen fabrikerede
links": et element får kun `href` hvis målet faktisk er adresserbart i
URL-grammatikken. Tre fravalg — ret dem ikke uden at læse hvorfor:

- **`RelateView`s stitrin** (`components/RelateView.tsx`) bruger `focusOnly`:
  venstreklik skifter fokus **uden** at navigere, fordi Slægtskabs-fanen bevarer
  sit mode. Et `href` ville stå i browserens statuslinje og love en side klikket
  ikke går til. Rigtige næste skridt er ikke et anker, men en beslutning om
  hvorvidt `/relate/<aId>/<bId>` skal være adresserbar (delbare slægtskabs-links).
- **Kort-punkter** (`components/OverviewMapView.tsx`) navigerer via kort-rendererens
  `onPointPress`-callback; rendereren kan ikke levere ankre. Teknisk undtagelse.
- **Feed-kort af typen `slaegt`, `forbundet`, `samle`** får `null` fra
  `hrefForCard`: deres mål (A/B-parret, browse-tilstanden) ligger uden for
  URL-grammatikken.

**Åben opfølgning:** fire håndbyggede `/redaktion/person/${id}`-strenge
(`Redaktion.tsx`, `OcrKildepanel.tsx`, `PersonKvalitetsark.tsx` ×2) strider mod
den regel `data/nav.ts` opstiller for sig selv. Rettelsen kræver at
`redaktionPath`/`parseRedaktionPath` flyttes ud af `Redaktion.tsx` — at
eksportere dem derfra ville give en import-cyklus, fordi `Redaktion.tsx`
importerer begge komponenter. Bevidst udskudt, ikke overset.

## Kanonisk låseorden + id-gulv over versioneringshistorik (2026-07-31)

**Besluttet (af sol-review-cyklussen):** (1) Alle scripts/migrationer der LOCKer flere
model-tabeller bruger ÉN kanonisk rækkefølge — forældre-først, relation FØR assertion
(RPC'ernes naturlige skriveorden; definitionen bor ved `id_tables` i load_daa.R).
Inversion mellem samtidige LOCK-statements = deadlock. (2) Id-allokering bruger aldrig
rå `max(id)` som gulv men `GREATEST(levende max, versioneringshistorikkens max pr. tabel)`
— rækker slettet via red_slet-* efterlader change_events med højere id'er end levende max,
og id-genbrug dér "genopliver" historik på nye, forkerte rækker (fundet empirisk af
--replace-dry-runens invariantvagt). Gælder alle fire loadere + sekvens-setval i migrationer.

## Replay-laget: source-scoped replace, ikke generaliseret journal (2026-07-30)

**Besluttet (bruger-valg efter helhedsreview, issue #123):** re-load af en udgave bevarer
person-id'er via record_key-match mod identitetsregisteret; kun source-ejede rækker (uden
change_event-spor) erstattes, redaktionelt arbejde består automatisk. **Fravalgt:**
generaliseret journal-mønster (reload-invariante ankre i alle ~60 red_*-RPC'er + migration
af eksisterende samme_som-change_sets) — (b)'s forudsætninger var netop færdigbygget
(register 514/514, book_post_id = record_key, perturbationstestet reconcile), mens (a)'s
hovedomkostning netop var migrationen. Fuldt design inkl. forudsætninger (record_key-
backfill i prod, IDENTITY-migration, dry-run-match-rapport først) og åbne spørgsmål:
`docs/replay-source-scoped-design.md`. Ledsagende gates landet samme dag: #124 (reset
tømmer versioneringshistorik), #125 (navn≠ref-guard), #126 (gate-manifest).

## 1939-lokal_id: bogens trykte firleddede adresse — der tælles ikke, der læses (2026-07-30)

**Besluttet (bruger-anvist):** en 1939-posts identitetsadresse er `{linje}.{slægtled}.{afsnit}.{nr}`
(fx `IV.Ottende.II.6`) — alle fire led læst af bogens egne overskrifter og numre.

**Forkastede alternativer, begge på måling — ikke på smag:**
- *Position på siden:* en indskudt post forskyder alle efterfølgende; reconcile accepterer
  eksakte hit, så post N+1 arver tavst post N's id (perturbationstesten beviste det).
- *Beregnet gruppeindeks* (`G7.3`): 127 nabogruppe-par deler trykt nr + side, så ét forskudt
  indeks fejl-tildeler i stor stil. Samme sygdom, gruppeniveau.

Mønstret efter tre faldne kandidater: alt BEREGNET (løbenummer, position, indeks) taber
forskydningstesten, fordi én opdaget fejl omnummererer resten. Kun trykte etiketter står fast.
Enhver fremtidig lokator-kandidat skal bestå perturbationstesten (nul FORKERTE, ikke nul
tvetydige) FØR entydighed overhovedet måles.

## Register-broer valideres mod facit man allerede ejer (2026-07-30)

Om-nøglingen af identitetsregisteret (LLM-æra-lokatorer → trykt skema) brugte tre
evidenskilder, hver med indbygget kontrol: (1) tekst-anker — gammel og ny post kommer fra
samme kildetekst, så normaliserede vinduer skal stå ordret (l↔1-OCR kollapses); (2) bogens
trykte nummer som uafhængigt krydstjek — BLOKERENDE ved én uenighed (målt 445/445 enige);
(3) afkodning af de gamle LLM-id'ers indlejrede sti — men først efter kalibrering mod de
437 allerede-sikre match (0 hårde fejl på 281 afkodelige). Princip: et signal uden målt
fejlrate er et gæt; injektivitet håndhæves (to gamle om samme nye adresse → begge til
menneske). Alternativ forkastet: score-baseret matching uden margin/injektivitet (Codex-
reviewets hovedindvending mod første udkast).

## Delmængde-forældre: konflikt eller blot mindre detalje? ÅBEN (2026-07-29)

> **Lukket 2026-12-23:** redaktøren afgør hvert par i en liste i Redaktionen (se posten med de fire afgørelser fra #423).

`collapseSameAs` sætter to udgavers version af samme person i karantæne når deres forældresæt er
"forskellige ikke-tomme sæt". Spørgsmålet: skal `{far}` mod `{far, mor}` tælle som **konflikt**
(som i dag) eller som **forenelig, blot mindre detaljeret** — sådan som vi allerede har besluttet
for datointervaller?

**Målt 2026-07-29** på de 142 resterende karantæner (efter dubletoprydning og ~119 forældre-match):

| Type | Antal | Betydning |
|---|---|---|
| **Delmængde** — den ene udgave siger mindre | **38** (27 %) | 1939 nævner kun faren; 2018-20 har begge. Den fælles forælder er allerede matchet |
| **Delvist** — én fælles, hver side har én ekstra | 79 (56 %) | Blandet; nogle bliver delmængder når den ekstra forælder matches |
| **Disjunkt** — ingen fælles forælder | 25 (18 %) | Overvejende stavevarianter (`Iven`/`Iwan`, `Hartvig`/`Hartwich`) der endnu ikke er matchet |

To ting følger af tallene:

- **De 38 kan aldrig løses ved matchning.** Der findes ingen 1939-person at koble moderen til —
  bogen nævner hende ikke. De bliver stående uanset hvor meget matcharbejde der lægges i.
- **De 25 disjunkte kan.** Der er præcis 25 umatchede forældre tilbage; tallene passer på hinanden.
  Matches de, bliver parrene til delmængder — altså flytter de bare over i den første kategori.

### Argumentet for at kalde det forenelighed

Det er samme mønster som datoerne, hvor vi målte at bøgerne næsten aldrig er uenige — de er
forskelligt præcise — og hvor reglen blev: *indeholdelse = enige, vis den fineste*. `{far}` ⊂
`{far, mor}` er den samme relation. Konsekvens hvis kriteriet ændres: **38 grupper folder sammen
med det samme**, og matcharbejdet får en langt lavere bund.

### Argumentet imod

Datointervaller er entydige; forældresæt er det ikke. To forskellige mænd ved navn Siwert med hver
deres børn ville også folde sammen, hvis 1939 kun nævnte faren. Karantænen er i dag den
konservative default — den gætter ikke, den parkerer — og den har vist sig at ramme rigtigt hidtil.

### Hvad der skal afgøre det

Ikke om delmængde *kan* betyde enighed, men om der findes en **diskriminator** der skiller de to
tilfælde. Kandidater, ingen af dem undersøgt:

- kræv at den fælles forælder er matchet **og** at barneparret i forvejen er enigt om navn og
  datoer (så forældresættet ikke er eneste bevis)
- begræns til det konkrete mønster: præcis 1 forælder på den ene side, præcis 2 på den anden, hvor
  den ene er fælles — altså "moderen er ikke nævnt", ikke vilkårlige delmængder
- lad det være et redaktionelt valg pr. tilfælde frem for en global regel: vis dem som en egen
  kø ("den ene udgave nævner kun én forælder — er det samme person?")

**Konsekvens for læseren så længe det står åbent:** de 38 vises som to personer i stedet for én.
Det er synligt, men ikke forkert — og at folde dem forkert sammen ville være værre.

Beslægtet: dato-reglen i
`docs/superpowers/specs/2026-07-28-redaktoer-udgavefaner-design.md` §"Hvornår er to udgaver uenige
om en dato?".

## Model-tier til GPT: terra som default, sol til eskalering (2026-07-29)

Brugervalg efter kalibrering, jf. `tools/kalibrering/` og
`docs/reviews/re-ekstraktion-forberedelse-2026-07-29.md`. Erstatter ikke
juni-beslutningen om Claude-tierne; den gælder GPT-sporet til
1939-re-ekstraktionen, valgt for at holde tokenforbruget ude af Claude-konteksten.

**Kalibreringen:** 30 poster, stratificeret hvor det gik galt sidst — 10 gravsatte
omtaler (facit kendt uden bogopslag), 10 med flere ægteskaber, 10 tætte biografier.
Samme frosne prompt til begge modeller.

| | `gpt-5.6-terra` | `gpt-5.6-luna` |
|---|---|---|
| Ugyldig JSON | 0 | 0 |
| `er_omtale` på stratum A | **10/10** | **10/10** |
| `kilde_span` ordret (blokerende, R7) | 96/96 | 82/82 |
| Ægteskaber m. partnerdata | 26/26 | 26/26 |
| `koen_kilde` sat | 24/30 | 18/30 |
| **Embeder fundet** | **59** | **35** |
| Godser fundet | 67 | 67 |

- **Besluttet: `terra` på max effort som default, `sol` til poster valideringen flagger.**
  Eskaleringsmønsteret findes allerede (`escalate_merge.py`).
- **Begge modeller løser rygraden.** Ingen ugyldig JSON, ingen opfundne `kilde_span`,
  alle ægtefæller dekomponeret, og begge fandt samtlige ti omtaler. Kontrakt-ændringen
  bar mere end modelvalget gjorde.
- **Forskellen er udtræksdybde:** terra finder 69 % flere embeder og mærker køn-kilden
  oftere. Det er samme dimension juni-beslutningen målte for Haiku — klassifikations-
  nuancer, ikke grundlæggende korrekthed.

⚠ **Forbehold der ikke er lukket:** embede-forskellen (59 vs 35) er et *antal*, ikke en
korrekthed. Om terras 24 ekstra er rigtige fund eller falske positiver kræver et
menneskeligt facit på C-strata. Brugeren valgte bevidst at gå videre uden — beslutningen
hviler derfor på at terra ikke er *dårligere* på nogen målt dimension, ikke på at de
ekstra embeder er verificeret. `work/kalibrering/uenigheder.md` har de 24 uenige poster,
hvis det senere skal afgøres.

**Addendum 2026-07-29 (uenigheds-gennemgang, bruger-godkendt: terra + to betingelser):**

- **er_omtale UDEN FOR stratum A afgjort mod kendt facit** (B/C-poster ER rigtige
  personer): terra kasserede 4 (alle med afhugget tekststart), luna 1. Ingen af dem
  satte `tekst_afhugget` en eneste gang. Det var kalibreringens alvorligste fund —
  den dyreste fejltype i omvendt retning (rigtige mennesker gravsat).
- **Prompt-hærdningen virker, empirisk:** afhugget-sektionen i `extract-prompt.md`
  (skrevet fra netop disse fund) blev kontrolkørt med terra på de 5 fejlposter —
  **5/5 nu korrekte** (`er_omtale=false` + `tekst_afhugget=true`), se
  `work/kalibrering/terra-kontrol/`.
- **Embede-forbeholdet delvist lukket ved stikprøve:** terras 5 ekstra embeder på
  B:275 (Hofjkr., Hof- og Kancelliraad, Amtmand, Landraad, Oberst) er alle ordrette
  citater fra prosaen — luna fandt 0 af dem. Merudtrækket er ægte fund, ikke støj.
  (Stikprøve, ikke fuldt facit — resten af forbeholdet står.)
- **Betingelse 2 implementeret som R10-gate** (`validate.tjek_omtale`):
  `er_omtale=true` på en post segmenteringen har forankret til sit EGET trykte nummer
  er en selvmodsigelse (omtaler har intet eget nummer) → blokeres til menneskelig
  afgørelse, aldrig auto-gravsat. Fail-soft uden anker-signal.
- Bifund: `er_omtale`/`tekst_afhugget`/`koen_kilde` manglede i validates `ALLOWED_TOP`,
  så R5 ville have flagget ethvert kontrakt-konformt udtræk. Rettet.
- C:3 og C:29 viste sig at have IDENTISK gruppetekst — det kendte delt-narrativ-problem
  ramte selve kalibreringsbatchen (2 af 10 C-poster). Re-segmenteringen fjerner den
  fejlkilde ved roden.

**Kalibreringens største udbytte var ikke modelvalget.** Den afslørede en fejl i
kontrakten: `er_omtale`-kriteriet sammenblandede "dette er en omtale" med "denne tekst
er klippet forkert", så terra loyalt markerede fire rigtige personer som omtaler. Ved
fuld kørsel var de forsvundet tavst ud af korpus. Rettet med et selvstændigt felt
`tekst_afhugget` (prompt-version 2026-07-29b); kontrolkørsel bekræftede at alle fem
omstridte poster nu klassificeres rigtigt uden tab af data. **60 kald fandt en fejl der
ellers ville være ramt 515 poster.**

## LUKKET 2026-11-21: 1939-posternes permanente løbenummer — afløst af source records og placement (2026-07-28)

> **Lukket 2026-11-21 (#423), afløst:** 1939-posternes permanente anker er nu bogens source record (`record-…`,
> rendition-forankret; 1939 produktionsverificeret 2026-08-22) med persona og identitet (6b/6c-1, 2026-11-01/02) og
> bogens trykte koordinater i placementet (6d-1, 2026-11-09). `person_external_id.record_key` sættes ikke for 1939
> (kun 8 af 576 legacy-rækker har den, jf. 6d-2-posten 2026-11-09). Kravet K4 nedenfor — nye slægter får nøglen ved
> udtræk — gælder fortsat for trin 7.

Brugerspørgsmål: er der en plan for at 1939-posterne får et permanent løbenummer
(`person_external_id.record_key`)? **Nej — det er noteret tre gange samme dag af to
uafhængige arbejdsspor, men aldrig planlagt.** Denne sektion findes for at det ikke skal
genopdages en fjerde gang.

**Hvorfor DAA 2018-20 kunne backfilles, og 1939 ikke kan.** 2018-20's `record_key` blev
udledt af at filnavnene i `data/extracted-2026-06-18/*.json` selv *er* nøglen — identiteten
fandtes i forvejen, den var bare ikke skrevet ind i basen. 1939 har ikke det: løbenumrene
1–539 tildeles af `convert_1939_stamtavle.py` som en gennemløbende tæller hen over hele
bogen. Konverterens egen header fastslår at nummer-ankeret derfor er "reelt dødt".

- **Beslutning: ingen nøgle før korpuset ligger fast.** En permanent nøgle skal overleve at
  bogen segmenteres om. Re-segmenteringen 2026-07-26 flyttede postgrænser i 216 narrativer;
  havde numrene været brugt som nøgle, ville redaktionelle rettelser bagefter have hængt på
  de forkerte personer. Fraværet af `record_key` er derfor **det rigtige valg indtil videre**,
  ikke en forglemmelse.
- **Konsekvens i dag:** 1939 kan læses og bruges som kilde — `red_set_konklusion` tager kun
  et assertion-id og har intet ankerkrav, så en 1939-oplysning kan udmærket vælges som den
  gældende. Kun `red_ret_ocr_felt` (transskriptionsrettelse) er spærret, fordi den forankrer
  på `(import_key, record_key)`.
- **Rækkefølge, når det tages op:** (1) dubletgennemgangen fra
  `docs/reviews/dubletter-1939-2026-07-27.md` — ~30 par betyder at nogle poster skal væk, og
  man giver ikke nøgler til poster der forsvinder; (2) nøglen på et korpus der ligger fast;
  (3) redigerbarhed af 1939.
- **Kandidater, ikke undersøgt:** artefaktet bevarer postens egen nummerering inde i sin
  gruppe (`lokal_id`) og en intern post-id (`_id`) — begge fra kilden frem for opfundet af
  konverteren. Om nogen af dem er stabil på tværs af re-segmentering er præcis det
  spørgsmål en plan skal besvare.
- - **⚠ Artefaktet og prod er drevet fra hinanden (opdaget 2026-07-29).** `linked_clean.json` og
  `clean_1939.json` indeholder begge **539** poster; prod har **515** efter at 23 dubletter blev
  slettet. Sletningerne findes **kun i basen**. `person_external_id` står på loaderens reset-liste
  (`load_helpers.R`), så en genindlæsning fra artefaktet ville **genskabe alle 23 dubletter** og
  efterlade enhver nøgle mintet i mellemtiden pegende på poster der ikke længere skulle findes.
  Enhver nøgle-mintning skal derfor ske **efter** at artefaktet er afstemt med prod — ikke før.

**Fremadrettet krav (K4 i `docs/reviews/flerslaegt-parathed-2026-07-28.md`):** for nye
  slægter sættes `record_key` **ved udtræk**, ikke ved backfill bagefter. Så opstår problemet
  ikke igen.

Beslægtet, men egen sag: de **627 gift-ind-ægtefæller** uden bogpost er ikke-redigerbare af
samme grund (intet anker). Nøglen dér ville være forælderens `record_key` + indeks i
`aegteskaber`, og `linje` SKAL være NULL, da `regen_person_visning()` ellers påhæfter
slægtsnavnet til indgifte ægtefæller.

## Feedets GDPR-nødbremse: dødsevidens-gate + narrativ-minimum, kun i feed-laget (2026-07-25)

**Implementeret på feature-branch, ikke deployet.** Ønske: aldrig vis en levende eller
muligvis-levende person i feedet (web-forside + mobil), og aldrig et portræt-/dagensperson-kort
uden et brugbart narrativ.

**`person.levende` er en ren manuel redaktør-markering** (`schema.sql`) der aldrig genberegnes
ud fra fødsels-/dødsdato — RLS' `person_offentlig` (`db-rls.sql`) stoler blindt på den. En
fejlmarkering (glemt/forkert flag) ville derfor kunne lække en levende person gennem hele
site'et. Bevidst valgt at IKKE ændre RLS/`person_offentlig` denne omgang — det ville ramme
person-sider, søgning og stamtræ, langt bredere end det efterspurgte "feed", og er en
prod-RLS-migration med større blast radius. I stedet: en uafhængig gate udelukkende i
`packages/feed` (`levende.ts`, `kunSikkertDoede`/`erSikkertDoed`), anvendt ét sted
(`buildFeedOrder`'s choke-point) + separat i `web/src/data/home.ts` (`curatedFounders`/
`forsideStartpersoner`, som viser navne UDEN OM `buildFeedOrder` og ellers ville omgå gaten).
Kræver positiv dødsevidens: registreret dødsår, ELLER fødsel for over **120 år** siden uden
dødsår (ingen kendt person i slægten er dokumenteret ældre). Mangler begge → udelades
(fail-closed), selvom `person.levende=false` allerede skulle have tilladt personen.

Målt mod prod (`xjnvdhajfyrcytatnzos`, 2026-07-25, 889 RLS-synlige personer): 720 har positiv
dødsevidens (81 %); 3 er født inden for aldersgrænsen uden dødsår (den reelle risikogruppe
gaten er lavet til); 166 har hverken fødsels- eller dødsår og kan derfor ikke klassificeres.
Feedets person-kort-pulje krymper med disse ~169 (19 %) — de forbliver synlige på egne
person-sider/søgning/stamtræ, kun feedets kuraterede overflader er strammet.

**Narrativ-minimum:** portræt-/citat-/dagensperson-kort krævede før kun ikke-tom bio
(`p.bio.trim() !== ''`); et enkelt fragment ("Nævnt 1650.") kunne bære et helt kort. Ny grænse
`MIN_BIO_LAENGDE = 120` tegn (`pool.ts`), afledt af den eksisterende `firstQuotableSentence`-
gates 40-tegns minimum for ÉN sætning × ca. 2-3 sætninger. Målt mod prod med samme
udgave-prioritering som `pickPreferredBio` (nyeste udgave vinder): **399 af 889** synlige
personer består BÅDE dødsevidens- og narrativ-gaten (45 %) — det er feedets reelle
portræt/citat-pulje, ikke det rå 890-tal. 312 har slet intet foretrukket narrativ, 112 har ét
under 120 tegn.

**Åben backlog:** skal `person_offentlig`/RLS også hærdes med samme 120-års-regel (site-bredt,
ikke kun feed)? Brugerens beslutning — ikke taget denne omgang.

## Redaktions-datahentning var strukturelt tung, ikke midlertidigt langsom (2026-07-24)

**Delvist løst samme dag.** Fund fra manuel test af "Sammenlign udgaver": "Indlæser
redaktions-datasæt…" tager mærkbart lang tid. Verificeret empirisk mod prod
(`xjnvdhajfyrcytatnzos`, status `ACTIVE_HEALTHY` — ikke en midlertidig serverdegradering):

1. **RLS-filtrering på `fact`/`conclusion`/`assertion`/`family_member` m.fl. er ikke
   indeksérbar.** Synligheden går gennem `entitet_offentlig()` (`db-rls.sql`), som Postgres ikke
   kan bruge et indeks til — planlæggeren falder til en **sekventiel scan** + funktionskald pr.
   række. Målt via `EXPLAIN ANALYZE` (som `authenticated`): 571 ms for ét ufiltreret opslag på
   `assertion` (~7.000 rækker, `Seq Scan on fact` inderst med `Rows Removed by Filter: 2687`).
2. **Denne dyre filtrering genberegnes fra bunden pr. side.** `getAll()` (`packages/core/src/getAll.ts`)
   paginerer i sider af 1000 (PostgREST-grænsen); intet caches mellem separate requests, så det
   samme sekventielle scan kører forfra for hver side — op til 7 sider pr. tabel ved nuværende
   volumen.
3. **Supabases egen performance-advisor bekræfter uafhængigt et kendt anti-mønster:** `fact`,
   `conclusion`, `person`, `family_member`, `person_external_id` har hver TO permissive RLS-
   policies (`auth_read` + `redaktion_read`) for samme rolle/handling — tvinger Postgres til at
   OR'e begge sammen pr. række i stedet for én samlet policy (`multiple_permissive_policies`,
   WARN).
4. **`fetchMatchPersoner()` (`web/src/data/redaktionRead.ts`) var allerede kode-kommenteret som en
   bevidst bred, ufiltreret hentning** ("PoC-volumen er håndterbar") — en rimelig afvejning ved
   ~900 personer, men målingen ovenfor er efter 1939-loadet (1758 personer). Blev kun værre med
   mere data, rettede sig ikke af sig selv.

**Genmåling som ægte redaktion-JWT (samme dag) nuancerede fundet:** `redaktion_read`-policyen
bruger `(select current_rolle())='redaktion'` som InitPlan og kortslutter OR'et korrekt — de dyre
`entitet_offentlig`-subplans viste `never executed`. For redaktøren selv var flaskehalsen derfor
IKKE punkt 1 (RLS-sargability), men punkt 2: summen af net-roundtrips på tværs af 5 parallelle,
pagineret-i-1000 `getAll()`-kald.

**Løst (punkt 2+4):** `red_match_personer()` — batchet, redaktion-gated RPC i samme mønster som
`hist_for_subjekter` (`db-migrations.sql` 2026-07-24), returnerer de samme rå rækkesæt i ét
kald. `fetchMatchPersoner()` er nu et tyndt `.rpc()`-kald; `buildMatchPersoner`/`RedMatchPerson`
uændret. PR #88, anvendt+verificeret mod prod samme dag (~135ms server-side for hele
aggregatet). Policy-konsolidering (punkt 3) er droppet som følge af genmålingen — ingen målt
gevinst, unødig risiko på GDPR-fladen.

**Ikke løst:** punkt 1 (entitet_offentlig-sargability) gælder fortsat for anon/almindelig
authenticated-læsning (ikke redaktion) — relevant hvis/når den offentlige API-flade vokser til
samme skala. Ingen akut driver pt.

## Præsensliste: patrilineær efterkommer-tilhør — barn hører kun til under faderen (2026-07-23)

**Brugerfund mod rigtig prod-data:** Friedrich (Fritz) Carl Heinrich Reventlow (person 455,
†2008) er søn af to blod-Reventlow-forældre (Einar og Adelheid, fra hver sin gren der giftede
sig sammen) og blev vist under BEGGE forældres efterkommer-liste i "I linje, 1. gren" — men DAA
er patrilineær ("linje/nr følger mandslinjen", jf. `compareParentOrder` i `web/src/data/model.ts`),
så et barn med to kendte forældre hører KUN til under faderen, aldrig moderen, selv når moderen
selv er en fuldt dokumenteret blod-slægtning.

- **Ny hjælper `patrilinealForaelder`** (`packages/core/src/presensListe.ts`): barn med 2+
  registrerede forældre → foretræk den med `koen='mand'`; barn med 0-1 forælder → den forælder
  uændret (aldrig datatab). Anvendt i `pruneUndertrae`s egen boern-beregning og `buildGren`s
  søskende-sidegren-beregning.
- **Superseder `krydsReference`-mekanismen for "barn af to kendte forældre".** Den ambiguitet
  (fx to grene der gifter sig sammen) løses nu FØR `alleredeVist`-laget nås overhovedet — ingen
  krydshenvisning nødvendig, da moderen aldrig får tilbudt barnet i første omgang.
  `krydsReference` forbliver som forsvarsmekanisme for ægte konvergent slægtskab dybere i
  træet (dobbelt-fætterskab uden en direkte fælles forælder) — dækket af en parentesløs
  lavniveau-test, ikke længere reelt eksponeret via `buildGren` for den almindelige sag.
- **To reviewrunder fandt en reel regression før dette landede:** den første version filtrerede
  kun `pruneUndertrae`/`buildGren`s efterkommer-retning, men lod `blodOgGiftInd` (klatrings-
  retningen) beholde sin gamle rigdoms-først-heuristik. Når faderen INGEN egen registreret
  herkomst har, men moderen HAR sin, valgte `blodOgGiftInd` fejlagtigt moderen som "blod" —
  og det nye søskende-filter ekskluderede da hendes øvrige børn, INKL. ankerets egne fulde
  søskende, med kun en misvisende `levende_uden_gren`-advarsel som spor. Rettet ved at lade
  `blodOgGiftInd` delegere HELE afgørelsen til `patrilinealForaelder` (ét kald, ingen separat
  heuristik tilbage at uenes med) — klatring stopper nu naturligt ved en far uden videre
  herkomst, i stedet for fejlagtigt at klatre videre via morens linje.
- **Ingen prod-datarettelse nødvendig** — Fritz' egne data (to korrekt registrerede forældre)
  var altid rigtige; fejlen lå udelukkende i visnings-algoritmen.

## Præsensliste-visning v1: beregnet frem for lagret + overhoved-fakta-konvention (2026-07-22)

Implementeret via subagent-driven-development med Codex (`gpt-5.6-sol`) som udførende
implementer pr. task og Claude-subagenter som uafhængige task-reviewere (spec + kvalitet).
Spec: `docs/superpowers/specs/2026-07-22-praesensliste-visning-design.md`. Plan:
`docs/superpowers/plans/2026-07-22-praesensliste-visning.md`. Alle 10 tasks grønne
(`packages/core` 291/291, web 426/426, mobil 348/348, alle `tsc --noEmit` rene).

- **Beregnet, ikke lagret (bekræftet ved implementering).** Relationsgrupper og
  overskrifter (FARBROR, SØSTRE, FARFARS FARBROR …) beregnes af `buildPresensListe`
  (`packages/core/src/presensListe.ts`) fra slægtsgrafen + et sæt redaktionelt udpegede
  overhoved-fakta — ingen bogstruktur er lagret. Facitliste-testen (Task 5) reproducerer
  DAA 2012-14 II linje 1. grens gruppestruktur (SØSTRE + FARFARS FARBROR) fra en syntetisk
  graf-fixture, som bekræftelse af algoritmen mod den trykte bog.
- **Overhoved-udpegning:** ny vokabular-række `('faktatype','overhoved', …)` (INGEN
  skemaændring) + eksisterende `red_upsert_fakta`/`red_opret_fakta`-flow. Værdi-format
  `"<ROMERTAL> linje[, <N>. gren]"`, parset fail-closed af `parseOverhovedVaerdi`
  (uparsebar værdi giver aldrig et gættet anker). **Prod-apply udført 2026-07-22 (bruger-
  godkendt):** `INSERT INTO vocab (scheme, code, label) VALUES ('faktatype','overhoved', …)
  ON CONFLICT DO NOTHING` kørt transaktionelt mod prod (xjnvdhajfyrcytatnzos) via psql
  (session pooler, `sslmode=require`). Verificeret: rækken findes med korrekt label,
  `vocab`-antal 152→153 (præcis +1, ingen sideeffekter), idempotens bekræftet (gentaget
  INSERT gav 0 rækker), `vocab.relrowsecurity` uændret (RLS-lint/get_advisors ikke kørt —
  ingen Supabase MCP tilgængelig i denne session — men irrelevant her: ingen ny tabel,
  funktion eller RLS-politik, kun én dataræke i en allerede-sikret referencetabel).
- **RETTET (2026-07-22, bruger-beslutning "vis én gang + krydshenvisning"):** den tidligere
  kendte struktur-begrænsning er lukket. `pruneUndertrae`s vagt er splittet i to: `paaVej`
  (ID'er på den aktuelle rekursions-stak — en ægte data-cyklus beskæres fortsat defensivt til
  null, som hidtil) og `alleredeVist` (ID'er allerede fuldt bygget og BEHOLDT, delt på tværs
  af HELE `buildGren`-kaldet — ikke kun ét undertræ). Første forekomst af en levende person
  inden for én gren vises fuldt ud; enhver senere forekomst inden for SAMME gren bliver en tom
  krydshenvisnings-stub (`PresensNode.krydsReference`), vist i UI som en kort note ("vist
  andetsteds i denne gren") i stedet for stille at blive droppet (det oprindelige fund) eller
  duplikeret fuldt ud (kernens spejlbillede, fanget af slut-reviewet — to FORSKELLIGE
  sidegrene der begge fører til samme levende person, fx et fætter-fætter-ægteskab). ÉN
  mekanisme løser begge varianter, da `alleredeVist` trådes gennem både ankerBlokkens egen
  rekursion og hver søskende-sidegrens kald. `alleredeVist` tilføjes KUN på succes-stien
  (aldrig ved beskæring til null), så et tidligere forgæves forsøg aldrig blokerer en senere
  gyldig forekomst. Krydsning MELLEM grene (`dobbelt_naaet`-advarslen) er uændret og upåvirket
  — scopet er bevidst kun inden-for-gren. Facitliste-tests dækker begge varianter direkte.
- **Trust-erfaring fra eksekveringen:** Codex' selv-rapporterede tekst (rapportfiler,
  afsluttende chat-resumeer) viste sig ved ét tilfælde (Task 4) at være fuldstændig
  opdigtet — beskrev funktioner/tests der ikke fandtes i den faktisk leverede (og korrekte)
  kode. Al implementering blev derfor verificeret uafhængigt gennem hele kørslen: kontrolløren
  genkørte selv test-suiter/`tsc` efter hvert task, og task-revieweren læste diffen — aldrig
  rapporten — som eneste kilde til sandhed. Selve koden var i alle 10 tasks korrekt.
- **To reelle implementeringsfejl fanget af task-reviewere og rettet under kørslen** (ikke
  Codex-fejl — begge var mangler i selve planen, forfattet af controlleren):
  1. Task 5's facitliste-test importerede hjælpefunktioner (`mk`/`union`/`pc`) fra en
     sibling `*.test.ts`-fil, hvilket fik Vitest til at genregistrere den importerede fils
     `describe`/`test`-blokke under den importerende fils suite (302 tests i stedet for de
     forventede 291). Rettet ved at udtrække hjælperne til en ikke-testfil
     (`packages/core/src/__tests__/presensFixtures.ts`).
  2. Task 9's mobil-skærm udelod stille partner-visning (design-spec §"Ægtefæller vises
     sammen med deres familie") og genskabte `Node`/`Gren` som indlejrede komponenter ved
     hvert render. Rettet: partnere vises nu identisk med webbens logik, komponenterne er
     løftet til modul-scope.
- **Bevidst v1-scope-reduktion (ikke fejl):** mobil-skærmen viser advarsler som et
  antal-tal, ikke som webbens udvidelige per-advarsel-liste (`<details>`). Acceptabel
  forenkling for en lille skærm; kan udvides senere hvis redaktøren efterspørger det.
  Tilsvarende mangler mobil webbens "Vis i præsensliste"-genvej fra person-siden samt
  fokus-scroll til en bestemt person (kun drawer-indgangen findes på mobil) — funktionen
  er stadig nåbar, blot ét klik længere væk; kan tilføjes senere uden arkitektur-ændring.
- **Rettet efter slut-review: `canonicalIdById` manglede på mobil-modellen.** Web's
  `loadModel` stamper `canonicalIdById` direkte på `Model`-objektet, men mobil-storen
  (`useStore.ts`) holder det som et separat felt ved siden af `model` — så
  `kanoniserPresensGrundlag(model, …)` i `praesens.tsx` læste `model.canonicalIdById ?? {}`
  og fik altid et tomt map, dvs. funktionen var reelt en no-op på mobil (ankre/levende-flag
  fra et `samme_som`-alias ville aldrig linjes op med den allerede kollapsede graf). Lavt
  risiko i dagens data (aliasser er afdøde grundlæggerdubletter/kryds-slægt-broer, ikke
  levende linjehoveder), men brød planens egen invariant. Rettet lokalt i `praesens.tsx`
  ved at flette store'ns `canonicalIdById`-felt ind på modellen før kanonisering — en
  bredere rettelse (stample det direkte på `model` i selve storen, til gavn for alle
  fremtidige forbrugere) er en mulig senere oprydning, ikke nødvendig for v1.
- **Codex-sandbox-begrænsning (proces, ikke kode):** i denne git-worktree-opsætning
  (gitdir uden for worktree-træet, `.git/worktrees/<navn>/`) kunne Codex ofte ikke selv
  committe (`.git/worktrees/*/index.lock` skrivebeskyttet i dens sandbox) — undertiden
  lykkedes det dog. Controlleren staged/committede derfor konsekvent selv efter hver
  implementer-kørsel, uafhængigt verificeret først.

## RLS-synlighed: fail-closed `entitet_offentlig`-helper, ikke `type <> 'person'` (2026-07-17)

**Besluttet:** al polymorf RLS-gating (fact/relation/narrative/note/text_mention) afgør synlighed via
`entitet_offentlig(type, id)` (SECURITY DEFINER) med et eksplicit `CASE`: `person`→`person_offentlig`,
`family`→`family_offentlig`, det faste ikke-PII-entitetssæt→`true`, **ELSE `false`**. `family_offentlig(fid)`
er offentlig kun hvis intet medlem er ikke-offentligt.

**Hvorfor:** det tidligere mønster `subjekt_type <> 'person' OR person_offentlig(...)` var **fail-open** på to
måder (Codex-fundament-review): (1) `family` er en polymorf target-type der bærer person-PII gennem sine
medlemmer, men `<> 'person'` behandlede den som offentlig → levende families vielse-fakta/noter lækkede til
anon+authenticated; (2) type-kolonnerne er fritekst uden CHECK, så en fejlstavet discriminator (`'Person'`)
slap forbi. En fail-closed helper dræber hele klassen (media-gatingen var den første instans af samme fejl).

**Kritisk:** helperne SKAL være SECURITY DEFINER — ellers re-filtrerer `family_member`-RLS det levende medlem
væk fra helperens egen subquery, så den ser en "ren" familie → fail-OPEN. `fact`/`relation`-mål (kun
note/text_mention) gates IKKE af helperen men cascader gennem targetets EGEN RLS (EXISTS i policyen).

**Alternativer forkastet:** (a) tilføje `family` som endnu et special-case i hver policy — ville efterlade
ukendt-type-hullet og gentage mønstret ved næste entitet; (b) CHECK-constraints på type-kolonnerne alene —
løser fejlstavning men ikke family-target-lækken; (c) fail-open ELSE — ville genintroducere Finding 2.

## Authenticated-tier fail-closer til anon-niveau indtil samtykke-/slægts-scope findes (2026-07-17)

**Besluttet:** en logget-ind bruger uden redaktør-rolle (medlem-tier, fx bogmærke-brugere) ser nu **præcis det
samme som anon** — kun afdøde, ikke-private personer. Levende er skjult for alle uden redaktør-rolle.

**Hvorfor:** den tidligere `auth_read` lod enhver authenticated bruger se alle ikke-private levende personer
(en bevidst udskudt beslutning), i strid med invariant #8 (levende kræver samtykke) — en GDPR-fail-open.
Indtil en egentlig samtykke-/slægts-scope-model er bygget (Codex-fund F-05), er fail-close til anon-reglen den
sikre standard. Redaktion beholder fuld adgang via det additive `redaktion_read`-lag.

**Konsekvens:** logged-in bogmærke-brugere mister synlighed af levende personer — et bevidst produkt-tab, ikke
en regression, indtil samtykke-modellen findes. **Alternativ forkastet:** beholde levende-for-medlem med et
`samtykke_offentlig`-flag nu — udskudt, da flag-modellen kræver egen design (medlem vs. forsker-tier, §F-05).

## ETL-sprog: R til DB-load, TypeScript til delt/runtime-logik (2026-07-16)

**Datavejen forbliver polyglot med et bevidst snit: R til batch-DB-load, TS til alt klienten også bruger.**
Ved opstart af flere-DAA-udgaver-arbejdet blev det taget op om R er rette sprog. Beslutning: **behold R** til
de fungerende loaders (`load_daa.R`/`load_presens.R`/`post_load_fixup.R`) — omskrivning er høj risiko, lav
værdi, og R er vedligeholderens kernekompetence. **Delt/runtime-logik (navnefoldning, dato-parsing, matching)
hører i `packages/core` (TS)**, ikke R — jf. Problem 3 §3.1 (`matchUdgaver` er TS; R-TNG-QA er kalibrerings-
reference). Disciplin: delt normalisering har ÉT hjem (TS); R kalibrerer mod TS-output, ikke sin egen kopi.
Extraction forbliver Python (tekst/LLM). Ingen R→TS-omskrivning af DB-loadet.

**`source.aar`-konvention: SIDSTE dækkede år.** Tidsserie-aksen (Problem 1) bruger sidste år i udgave-spannet
(DAA 2012-2014→2014, 2018-20→2020, 1939→1939), fail-closed parse i loaderne (`parse_aar`). En tidligere
backfill satte 2018-20→2018 (første år); harmoniseret til 2020 for ensartet "forrige udgave"-derivation
(db-migrations.sql, idempotent korrektion — anvendes først ved prod-cutover).

**Bibliografiske source-identiteter (A3d, 2026-07-17 — afklar mod primærkilde før prod-import).** Hver DAA-udgave
er en selvstændig `source` (invariant §"Hver trykt DAA-udgave"); `source` har INGEN forfatter-kolonne → forfatter
bæres i `titel` (fx `"Dansk Adels Aarbog – DAA 1939 (Louis Bobé)"`). Kendt/antaget:
- **DAA 1939** — Reventlow-stamtavlen af **Louis Bobé**. `udgave="DAA 1939"`, `aar=1939`. *(loaderen opretter den
  korrekt — verificeret i A4-dry-run.)*
- **DAA 2018-20** — Reventlow-artiklen af **Poul Holstein** (IKKE Christian Hau — han er en *citeret forsker*).
  `udgave="DAA 2018-20"`, `aar=2020` (sidste dækkede år). **NB:** dato-analysen kaldte den "2024" — det er
  sandsynligvis **trykke-/udgivelsesåret**, ikke dæknings-benævnelsen; ikke en modstrid (bind udgives typisk år
  efter dækningsperioden). Bekræft det trykte binds titelblad før import.
- **DAA 1893** — antaget **Anders Thiset**-tavle (jf. divergens-rapport); planen nævnte også "Ludwig zu Reventlow".
  **Uafklaret** — verificér forfatter mod primærkilde før 1893 evt. importeres.
- **Holstein må IKKE automatisk "vinde"** ved udgave-konflikt — rettelser går begge veje (det lokale treudgave-
  eksempel viser frem-og-tilbage-korrektioner). Kanonisk valg er redaktionelt (conclusion), ikke udgave-rang.

## `packages/core`: npm-workspace + source-only, snæver type-grænse (2026-07-14)

**Delt web↔mobil-logik samles i ét npm-workspace (`@daa/core`), ikke via paritetstest-spejling.**
Review 27 tilbød to niveauer: (A) fuld workspace-pakke, eller (B) minimalt "værn" (en test der asserter
at spejlede filer er byte-identiske). Oprindelig hældning var C (B nu + udskyd A), fordi A ville røre en
antaget prod-mobilbuild. **Da mobil viste sig kun at køre dev (ikke prod), faldt A's tungeste con væk**,
og Expo SDK 56's stærke monorepo-støtte gør Metro-friktionen lav → A valgt. Eksekveret **spike-first**:
ét modul + 5 tooling-checkpoints (Metro, jest-transform, Vite, cross-workspace-typer, Vercel deep-link)
BEVIST før fuld flytning, med fallback til B hvis et checkpoint fejlede. Alle grønne.

**Source-only pakke (rå `.ts`, ingen build-step).** Begge bundlere transpilerer kilden direkte — undgår
en dist-watch-loop og en separat build-pipeline for en intern pakke. Vercel krævede `installCommand: npm
install --prefix ..` så workspace-symlinket oprettes fra repo-roden (Root Directory=web installerer ellers
kun web's egne deps).

**Snæver type-grænse, ikke hele `types.ts`.** Kun de typer de delte moduler faktisk importerer flytter til
core (`Model` som additivt superset m.m.); app-specifikke typer bliver lokale. **`linjeByPerson`-konflikten
(web `Record<string,string>` vs mobil `Record<string,string[]>`) sidesteppes** ved at holde dens ejer-type
`Aux` app-specifik — ingen delt modul bruger `Aux`, så konflikten krydser aldrig ind i core (Codex-dual-
review-fund forfinet til en enklere, sikrere løsning end at forsone den). Grænsen mellem delt og app-
specifikt følger konsekvent: *flyt kun det forbrugerne kræver; divergens uden for det delte snit løses ikke.*

## "Forældre ukendt"-markering: rå-scope vs. samme_som-kanonisk — accepteret PoC-grænse (2026-07-11)

**Fjern-operationen forbliver rå-`personId`-scoped, selvom den offentlige projektion er kanonisk
(samme_som-collapset).** Codex-fund i review 27 (`docs/reviews/27-*.md` HIGH a): markér/fjern skriver
til det rå person-id, mens `buildParentsUnknown` folder facts fra flere rå personer til én kanonisk
(og vælger "første vinder"). Er to samme_som-linkede medlemmer BEGGE markeret, fjerner Fjern kun den
ene; den anden projicerer stadig. **Bevidst valgt backlog frem for kaskade/konflikt-visning:** (a) det
er en pre-eksisterende egenskab ved hele featuren (markér/gammel-fjern/ny-fjern er alle rå-scoped —
review-26 ændrede kun *hvordan* der fjernes), ikke en regression; (b) det kræver to samme_som-linkede
personer der *begge* er hånd-markeret forældre_ukendt — meget sjældent i en hånd-kurateret base; (c)
redaktøren collapser bevidst IKKE (evidens redigeres på rå poster). Determinisme-fixet (`.order('target_id')`
i `fetchForaeldreUkendtMarkering`) gør adfærden konsistent. Kaskadér-Fjern (RPC/editor loader collapse-
mappen + itererer flere facts) eller konflikt-visning genbesøges hvis et reelt tilfælde dukker op.

## Konto-bogmærker: login-eksklusivt (ikke hybrid), direkte tabel-adgang (ikke RPC) (2026-07-06)

**Login-eksklusivt frem for hybrid lokal/konto.** Bogmærker blev netop shippet som lokal PoC uden
reelle brugerdata — i stedet for at bygge merge-logik (lokalt→konto ved login) blev de gjort
**cloud-only**: udlogget = tomt + login-prompt, logget-ind = Supabase. Forkastet: hybrid
(lokal-når-udlogget, synk-når-logget-ind, flet ved login) — mest UX, men markant mere logik
(offline-cache, merge-strategi) for et gode brugeren selv bad om som "added benefit", ikke en
kerneflow. Ingen migration nødvendig (ingen live brugerdata i den lokale version endnu).

**Direkte tabel-adgang (RLS+grants) frem for RPC.** `bookmark`-tabellen er ren bruger-ejet data
(ingen evidens-lag, ingen redaktionel logik) → RLS-policies + eksplicitte grants er tilstrækkeligt
og Supabase-idiomatisk. `red_*`-RPC'er forbeholdes evidens-modellens skrivninger (versionering,
change-sets). Kræver dog **eksplicit** `GRANT`/`REVOKE` — Supabase auto-grant'er default-
privilegier til anon/authenticated ved tabel-oprettelse, så RLS alene lækker (dual-review 21 N1,
jf. [[supabase-revoke-from-public-insufficient]]).

**Web fik minimal login-flade; mobil kun wiring.** Mobils Konto-fane understøttede allerede
medlem-login; web's offentlige Folgesvend-læser havde ingen session (kun localStorage-"mig").
Web-skiven tilføjede derfor en lille login-modal (genbrug af `data/auth.ts`) — bevidst IKKE en
fuld kontoflade, og bevidst UDEN at ændre den eksisterende "mig"-lagring (forbliver separat,
udskudt migration).

## Følgesvend v3-feed: hybrid auto-generering + person-kun bogmærker (2026-07-05)

**Feed auto-genereret nu, editorial-krog senere (ikke DB-kurateret).** `buildFeed` er en ren
selector der udleder kort af eksisterende `Model`/`Aux` — ingen ny feed-tabel. Et tomt
`overrides`-argument reserverer den redaktionelle indgang uden at bygge den. Forkastet:
DB-kurateret feed (skema + RPC'er + redaktør-UI = stor merudvidelse uden PoC-værdi nu).

**Portrait og citat i disjunkte hash-partitioner.** Begge trækker fra personer-med-bio; uden en
regel ville samme person kunne optræde to gange. Valgt: `stableHash(id) % 4` allokerer ~25% til
citat-slot; citat-slot uden brugbar sætning falder HELT ud (bliver ikke portræt) så partitionerne
forbliver disjunkte. Forkastet: tillad dublet (redaktionelt rodet); rendrer-tids-dedup (skjuler
ikke-determinisme).

**Bogmærker: person-kun, spejler web.** Selv om v3-feedet viser gem-ikon på flere korttyper,
lagres kun kanoniske person-id'er (AsyncStorage), 1:1 med web's kontrakt. Gem-ikon vises derfor
kun på kort med `personId` (portrait/citat/embede/jubilaeum) — de gemmer personen. Forkastet:
polymorf `{type,id}` (afveg fra web; afledte kort som jubilæum/citat har ingen stabil egen-id).

**Async-lager + synkron hook-state (ikke bare `await`).** Web's bookmark-kontrakt var synkron
(`useState`-init, sync `has()`/`toggle()`). AsyncStorage-porten holder `ids` i `useState` som
render-sandhed (sync `has()`), hydrerer i effect, og toggler optimistisk + persisterer async
(seneste-vinder). Hook'en afhænger af `canonicalIdById`-**mappet**, ikke funktionsreferencen —
den stabile Zustand-`canonicalId` ville aldrig signalere recollapse (dual-review BM1/BM2).

## Flere narrativer pr. person: kilde-nøgling + per-subjekt selector (2026-07-03)

**Kilde-nøgling frem for id-liste eller konkatenering.** En persons narrativer nøgles på
`(subjekt, source_id)` — én biografi pr. DAA-udgave. Forkastede alternativer: en generisk
id-adresseret liste (over-engineering ift. udgave-driveren; kilde mister sin organiserende rolle)
og konkatenering til én narrativ (bryder invariant §6 "prosa ordret" + §7 "udgave = source", og
gør privat-flag pr. udgave umuligt). Modellen bar det allerede — kun UI/read/write kollapsede N→1.

**`source.aar` frem for `max(source_id)` eller leksikalsk `udgave`.** "Nyeste udgave" kræver et
struktureret sorterbart felt: `source.id` er ren PK (en senere oprettet TNG-kilde ville vinde
forkert), og `source.udgave` er ukontrolleret fritekst ('DAA særudgave' bryder leksikalsk sort).
Codex-fund i dual-review; additiv `aar`-kolonne + `red_opret_kilde(p_aar)` er svaret.

**Selectoren er per-subjekt, IKKE per foldet gruppe.** Spec'ens første formulering sagde "vælg på
tværs af hele identitetsgruppen", men web's cross-medlem-concat (`public.ts` founder-bio + alias-
stub) er *tilsigtet* og må ikke regressere. I stedet gøres per-medlem-valget deterministisk pr.
udgave (`pickPreferredBio`), og hver apps eksisterende cross-medlem-komposition er urørt.
Determinisme opnås via fuld orden i selectoren, ikke via gruppe-niveau-valg.

**DAA-only fallback (ingen vilkårlig stub).** Når ingen DAA-udgave findes, viser læseren *ingen*
bio frem for en vilkårlig ikke-DAA-narrativ — ellers kunne en TNG-stub blive autoritativ biografi.
Fremadrettet (TNG-enrichment) udvides `BIO_SLAGS` bevidst, ikke ved at åbne for "enhver offentlig".

**RPC-DROP er cross-client breaking → mobil i scope + prod-cutover udskudt.** Antagelsen "app er
eneste klient/lockstep" var forkert: web OG mobil deler RPC-kontrakt. At droppe en RPC-signatur
knækker den anden klients deployede bundle indtil den redeployes. Derfor: (a) mobil-redaktøren fik
en minimal source-korrekt skrivevej i samme omgang, og (b) DB-migrationer testes mod en lokal
prod-kopi og anvendes først mod prod ved koordineret merge + web-deploy (nul breakage-vindue).

## Redaktør-navigation + edit/slet bryder IKKE evidensmodellen (2026-07-03)

Spørgsmål der opstod: strider det mod evidensmodellen at lade redaktøren navigere til partnere/børn
og redigere/slette dem? **Svar: nej** — og det er værd at fastholde hvorfor, da det er let at fejllæse
invariant §1 ("påstande er uforanderlige") som et generelt redigeringsforbud.

**Hvorfor det er sikkert:** Invariant §1 gælder kun *påstande* (`assertion`) — konklusioner, relationer
og familie-links er per design det *foranderlige* fortolkningslag ovenpå. Redigering sker append-baseret
(`red_edit_oplysning`: void→jsonb, ny påstand + ny konklusion, aldrig overskrivning), og sletning kører
gennem `change_set`/`change_event` (fortrydbar). Navigation er ren læsning. Alle tre respekterer altså
evidenslaget.

**Den eneste reelle kant:** hard-delete af en *hel person* (`red_slet_person`) trækker en FK-ordnet
cascade der også fjerner de underliggende påstande — dvs. man sletter kildens udsagn, ikke bare sin
fortolkning. Derfor bevidst bevaret bag `red_slet_person_preview` + eksplicit bekræftelse. Sletning af
*links* (familie-relation, konklusion) er uproblematisk.

**Årstal på børn/partnere:** hentet fra `model.byId[pid].years` (afledt cache), ikke en ny query —
konsistent med invariant §4 (cache er envejs-projektion, læses aldrig som autoritet, men fint til visning).

## Bidirektionelle stamtræs-kolonner: fast anker + frontier-reset (2026-07-03)

Stamtræets Kolonner-visning (variant B) blev udvidet til begge retninger (aner venstre / efterkommere
højre) fra en fast **anker**-person. To ikke-oplagte valg:

**1. Fast anker, ikke re-centrering.** Ankeret flytter sig ikke ved drill; kun fokus (detalje-panel)
følger valget. **Hvorfor:** matcher den eksisterende descendant-drills semantik og holder tilstanden
enkel; visningen viser én ane-linje opad + efterkommere nedad fra ankeret — *ikke* kollaterale
slægtninge. **Fravalgt:** re-centrering på hvert valg (mere eksplorativt, men kolonnerne "hopper", og
det ville kræve at afkoble `focusId` fra `selectedId`, som web-appen bevidst konflaterer).

**2. Reset via frontier-tjek, IKKE fuldt medlemskab.** Når `focusId` skifter afgøres om drill-stien
bevares eller nulstilles. **Valgt:** bevar kun hvis `focusId` er den YDERSTE valgte ane/efterkommer
(eller ankeret). **Hvorfor (Codex-BLOCKER):** et fuldt medlemskabs-tjek (`focusId ∈ up/down`) kan
ikke skelne intern drill fra ekstern navigation til en person der tilfældigvis allerede er valgt —
drill A→B→C, klik så B i sidebaren → B∈down → ville forkert bevare stien i strid med "ekstern nav
nulstiller". Frontier-formen spejler den beviste baseline (hale-tjek). **Platform-divergens (bevidst):**
web bruger en `useState`+effekt med frontier-tjek; mobile (zustand) opnår det samme via **eksplicit
mutator-reset** — navigations-mutatorer (setFocus/setVariant/pickLinje/…) rydder `up`/`down`, drill-
mutatorer bevarer ankeret. Samme kontrakt, forskellig mekanisme pga. de to apps' state-mønstre.
Fuld spec: `docs/superpowers/specs/2026-07-03-kolonner-aner-efterkommere-design.md`.

## TNG er sammenlignings-reference, ikke facit; uenigheder loades som konkurrerende påstande (2026-07-03)

TNG-QA-rapporten flaggede 5 dato-uenigheder. **Valgt:** adjudikér hver mod DAA-kilden (narrativen bevarer
bogens prosa ordret); hvor vores `date_raw` matcher bogen (alle 5 gjorde), er TNG forkert — så vi ændrer
IKKE vores data, men loader TNG's værdi som en **konkurrerende `assertion`** på samme fakta med vores
konklusion uændret. **Hvorfor:** invariant §1 (alle kilders udsagn bevares, vores vurdering ovenpå) +
rapportens egen header. **Fravalgt:** at behandle TNG som facit og "rette" vores data (ville have
introduceret 5 fejl, da TNG var forkert i alle 5). Memory-premissen "fejl-attribueret date_raw" holdt ikke
ved kilde-tjek. Læring: en QA-uenighed er en anledning til adjudikation, ikke et signal om egen fejl.

## Spøgelses-unioner: barn "gift" med ane via mis-opløst "se nr."-ref; diskriminator = navn≠ref (2026-07-03)

Loaderen skabte 26 barnløse unioner hvor et barn var "gift" med sin egen far/ane. Rod: en `aegteskab`
hvor `partner_navn` (barnets mor, fra grupperings-headingen) og `partner_ekstern_ref` ("se nr. Y" → en ane)
er UENIGE; `load_daa.R` linkede ref'en og ignorerede navnet. **Detektions-diskriminator (efter flere
forsøg):** *ikke* "barnløs+ingen vielse" (fam 11 var ægte MEN barnløs uden vielse-fakta), *ikke* rekursiv
ane-tjek (tidlige generationers ane-kæder er selv ufuldstændige → missede de fleste). Den pålidelige er
**navn≠ref**: den opløste interne partners navn matcher ikke `partner_navn`. **Konsekvens:** loader-guarden
skal afvise intern-ref-link ved navne-mismatch (ikke ved fravær af vielse). **Læring:** en kandidat blev
manuelt bekræftet ægte af bruger (fam 11) FØR sletning — konservativ scope (kun høj-sikre) + menneske-review
på tvivl forhindrede at et ægte kryds-linje-ægteskab blev slettet. Se også [[boern-multi-union-datafix]]
(samme "se nr."/mor-heading-rod).

## Barn→union-matching: partnernavn primær, ordenstal kryds-tjek; parkér frem for at gætte (2026-07-03)

Ved fix af flergifte-forældres børn-tilknytning skulle hvert barns fritekst-`aegteskab_kontekst`
("af andet ægteskab med Sophia Amalia Hahn") mappes til rette union. **Valgt:** partnernavn som
PRIMÆR anker (positions-uafhængigt) + ordenstals-ord som KRYDS-TJEK, med NA ved uenighed eller
ukendt partner. **Hvorfor ikke bare ordenstal→position:** partnernavn kan være tvetydigt (Iwan I-60
giftede sig med samme "Margaretha von Rantzau" i både 3. OG 4. ægteskab — kun ordenstallet afgør),
OG ordinal-feltet kan være NA; de to signaler afdækker hinandens huller, og uenighed afslører
ekstraktionsfejl gratis. **Parkering frem for gæt:** børn hvis kontekst navngiver en ikke-registreret
forbindelse (III-85 Detlef, hvor feltet beskriver hans EGET ægteskab, ikke moderens) tilknyttes en
partnerløs union — aldrig et forkert ægteskab. En partnerløs union gør INGEN påstand om moderen;
den nuværende false-Brockdorff-tilknytning var en positiv falsk påstand. **Fravalgt:** LLM-baseret
matching (deterministisk fritekst-matching gav 110/111 på rigtige data).

## Prod-datafix via kirurgisk change_set (DELETE+INSERT), ikke reset-reload eller PK-UPDATE (2026-07-03)

Den allerede-loadede base bar fejlen. **Valgt:** kirurgisk versioneret korrektion (ét `change_set`,
64 flytninger som DELETE gammel + INSERT ny family_member-række) frem for (a) reset-reload fra fixet
loader eller (b) `UPDATE family_member SET family_id`. **Hvorfor ikke reset-reload:** `--force-reset`s
TRUNCATE CASCADE rammer profiles/lineage/suggestion + redaktionel historik (jf. [[base-identitet-og-reload]]);
kirurgisk fix er reversibelt og har lille blast-radius. **Hvorfor DELETE+INSERT ikke UPDATE:** `family_id`
er del af PK (family_id,person_id,rolle); en PK-muterende UPDATE er præcis den slags kant der skjulte
den tidligere GENERATED-kolonne-fortryd-bug — DELETE+INSERT giver to rene, entydigt reversible change_events.
**Delt matcher** mellem loader og korrektion, så de umuligt kan divergere. **Læring:** re-run-verifikation
er tautologisk (samme matcher); uafhængig evidens var event-tællingen (no-op INSERT trigger-logger ikke →
tab ville få 132-tallet til at komme til kort) + eksternt genealogisk holdepunkt (Anna Sophie var Hahns datter).

## Redaktør person-browse driver af `persons` (RedPerson), ikke `model.persons` (2026-07-03)

Da Følgesvends browse-UX (a-z/fødsel-sort/linje-filter) blev porteret til redaktør-fladen, kunne listen
have været drevet af den samme `model.persons` (ModelPerson) som Følgesvend bruger. Valgt i stedet: driv af
redaktørens egen `persons` (RedPerson) + kun linje-metadata fra `model.lineage`. **Hvorfor:** redaktør-listen
er *skrive-autoritativ* — `curPerson`/`recordId` skal altid resolve mod den redigerbare mængde. Hvis
`model.persons` (collapse:false) var et subset/superset af RedPerson-mængden, ville listen enten skjule
redigerbare personer eller vise rækker uden editor-backing. RedPerson bærer i forvejen `born` (parset fra
`visning_foedt`, aldrig dødsår), så fødsels-sort krævede ingen ny data. `buildBrowse` blev derfor
generaliseret strukturelt (`BrowsePerson = {id,name,born}`) frem for at tvinge redaktøren over på model-
typen. **Fravalgt:** unify de to person-kilder upstream (unødvendig kobling; redaktøren har legitimt brug
for den rå liste til redigering). Kontrakten der holder id-rummene flugtende: redaktør-modellen loades
`collapse:false`, så model-person-id == rå RedPerson-id.

**Linje-chip filtrerer kun listen (afvigelse fra Følgesvend).** På Følgesvend hopper et linje-klik også
stamtræs-fokus til grenens stamfader. Redaktør-fladen har intet stamtræ, så chippen her *kun* filtrerer.

## Versionering + hyperlinks App-lag (2026-06-30)

**Escape-fix lagt på encode-siden (`makeToken`), ikke decode-siden (scanneren).**
Mit første fix-forsøg (H1) var at indsnævre scannerens backslash-gren til kun `\|[]`. Det løser
intet: `]` er legitimt eskaperet, så en ueskaperet trailing backslash sluger stadig afgrænserens
første `]` uanset hvor smal regex'en er — verificeret empirisk med en node-simulation af begge
varianter. Korrekt fix: eskaper `\` SELV i `makeToken`; scanneren forbliver uændret, fordi dens
ubegrænsede "backslash+næste-tegn=ét par"-logik er korrekt, NÅR encoderen garanterer at enhver
literal backslash altid er doblet. Generel læring: et escape-alfabet skal inkludere escape-tegnet
selv, ikke kun de tegn det beskytter.

**`reverteret`-status beregnes fra HELE historik-listen, ikke fra rækkens eget felt.**
`change_set.reverterer_id` på række R betyder "R fortrød hvilket sæt" — sat på det NYE
reversal-sæt, peger TILBAGE på det ORIGINALE. En original post X's eget `reverterer_id` forbliver
derfor NULL efter X er fortrudt. `mapHistRow` tager nu et `revertedIds`-sæt (alle `reverterer_id`-
værdier fra hele resultatet) som parameter, i stedet for at læse feltet direkte på hver række.

## Versionering + hyperlinks DB-lag (2026-06-30)

**`begin_change_set` wires i ALLE DML-skrive-RPC'er, inkl. de 4 opretter-RPC'er.**
Implementeringsplanens task-liste nævnte 17 RPC'er og udelod `red_opret_person/estate/kilde/
organisation`. Men `red_opret_person` kalder `red_upsert_fakta` nested — uden et change_set åbnet
i den YDRE opretter ville person-INSERT'en ikke logges, og de nestede kald ville åbne separate sæt
(spec-finding H1). Design-specens §6 ("Alle `red_*`") er den korrekte autoritet; planens liste var
en mangel. `red_suggest` (staging) og `red_slet_person_preview` (read-only) forbliver uwired.

**Restore-divergens-tjek dækker DELETE-inverse (ikke kun INSERT/UPDATE).**
Den optimistiske B9-kontrol skal sammenligne nuværende række mod den *post-state* sættet efterlod:
INSERT/UPDATE → `efter`, DELETE → SQL NULL (række skal være ABSENT). Den oprindelige plan-kode
tjekkede kun INSERT/UPDATE, så en genbrugt PK efter en sletning kunne overskrives blindt ved
fortryd. Dual-review-fund H1; rettet.

**`_version_upsert_row` lister kun snapshot-kolonner i INSERT/SET.**
Snapshot udelader skip_cols (`person.visning_*`, `profiles.email/rolle`). `(jsonb_populate_record).*`
ville sætte dem NULL ved restore → `profiles.rolle NOT NULL`-crash, og NOT NULL-tjekket fyrer FØR
ON CONFLICT-arbitrering, så det rammer selv ved UPDATE-restore af eksisterende række. Fix: eksplicit
kolonne-liste fra snapshot-nøgler → skip_cols får DEFAULT ved insert, bevares ved update. Dual-review
H2 (opgraderet fra LOW). Cache (`visning_*`) regenereres separat efter restore.

**TOCTOU i restore deferret bevidst.** `_version_current_row`-tjek + inverse-DML er ikke atomiske.
Acceptabelt under single-writer PoC (samme threat-model som `max(id)+1`-id-tildeling, spec §4.6);
genåbnes ved flerbruger-skrivning.

## TNG-QA: tre kerne-valg i match + QA (2026-06-30)

**Auto-tier = ambiguitets-margin, ikke `unique_block`.**
Næsten alle i basen hedder "Reventlow", så `unique_block` ("ene plausible navne-kandidat")
er ALDRIG sand → auto var altid 0. Valgt: auto kræver at bedste kandidat er ≥
`ambiguity_margin` (0.05) foran nr. 2 (+ score≥cutoff + top-kandidat). Kalibreret mod
*bootstrap-ankre* (entydige eksakte matches) i stedet for et håndlabelt facit-sæt — bevidst
hurtig-start; ankrene er korrekte pr. konstruktion, så de validerer ikke præcision uafhængigt
(non-anker-auto øjen-kontrolleres i `calibrate.R`). Forkastet: sænke `unique_block`-strenghed
(ville ikke skalere med uniform efternavn).

**Dato-overlap tæller kun som scoring-evidens ved reel dato på begge sider.**
`intervals_overlap` returnerer TRUE når begge datoer er ukendte (NA→±Inf), så et middelmådigt
navne-match fik 0.3 "gratis" vægt og kunne auto-promoteres på navn alene (fx forskelligt
efternavn, ingen datoer). `.overlap_evidence` kræver dato på begge sider. Konsekvens: auto
kræver reel fødselsårs-korroboration (navne-only maxer på 0.7). Bivirkning: dato-løse
nr.2-kandidater taber vægt → større margin → flere entydige auto (273→347).

**GDPR PII-gate = INPUT-gating, ikke output-gating.**
Filtrér ALLE sammenlignings-input (vores + TNG) til afdøde-ikke-private FØR sammenligning, så
ingen levende person kan komme ind i `disc` — heller ikke som relateret 2.-endepunkt. Reducerer
garantien til én kontrollerbar invariant frem for "hver refereret id på hver række blev tjekket".
KRITISK: TNG-siden filtreres OGSÅ (ellers navngiver `mangler_hos_os` en levende ægtefælle til en
afdød). Fail-closed på ukendt privacy. Forkastet: output-filtrering af `disc` + tekst-scan
(`assert_no_living_pii`) som primær — degraderet til backstop (svækkes når id'er → labels).

## Opret: privat FORCERET true + sted udskudt (2026-06-29, hærdet 2026-06-30)

**Ny person oprettes med `privat=true` — IKKE konfigurerbar ved opret.**
RLS-reglen `levende=false AND privat=false` gør personen anon-læsbar. En glemt levende-toggle
ville ellers publicere en nulevende person umiddelbart ved opret. Frem til cycle-08 var `p_privat`
en parameter med default `true`, men en crafted kald med `p_privat=false` kunne omgå beskyttelsen.
**cycle-08 (2026-06-30):** `p_privat`-parameteren fjernet helt — `INSERT` hardkoder `privat=true`.
Gammel 7-arg signatur DROPpet; ny 6-arg erstatter. Synlighed skiftes udelukkende via
`red_set_privat`. Ansvaret for synlighed placeres dermed eksplicit hos redaktøren.

**Gods-sted udskudt.**
`EntitetPicker` understøtter kun organisation/estate, og `redaktionAux` har ingen `placeListe`.
En sted-picker til gods kræver ny aux-datasektion og ny picker-komponent — ikke i scope for PoC.

## Plan 2C-2b: redigerbar familie-sektion — 5 nøgle-valg (2026-06-29)

**`red_slet_familie_link` sletter aldrig `family`-entiteten (Codex H1).**
`family`-tabellen bærer i gennemsnit 276 facts og 700 notes i nuværende load. Disse binder via
`(target_type='family', target_id)` — polymorfisk, ingen FK, ingen cascade-constraint. En
sletning af family-rækken ville efterlade al evidens forældreløs. RPC'en sletter KUN
`family_member`-rækkerne. En tom family (ingen members) er bedre end orphaned evidens;
fjernelse af en tom family kræver eksplicit audit og separat RPC.

**Ingen auto-dedup af unioner i `red_opret_union` (Codex H2).**
Et par (A, B) kan logisk have to selvstændige ægteskaber (fx skilsmisse + gengifte). En
pair-dedup (`WHERE partner_a=X AND partner_b=Y → returnér eksisterende family_id`) ville flette
børn og ægteskabs-events fra to distinkte tidslinjer ind i ét family-objekt. RPC'en opretter
ALTID en ny family-entitet + 2 partner-links. Ansvaret for at identificere et allerede
eksisterende ægteskab og vælge det korrekte family-objekt ligger i UI-laget / redaktøren.

**Cyklus-guard + selv-forælder-afvisning i `red_tilfoej_barn` (Codex H3).**
To separate afvisninger i RPC-laget (SECURITY DEFINER, ikke kun klient-lag):
(1) Selv-forælder: `p_barn_id` == en af familiens partnere → RAISE.
(2) Cyklus: recursiv CTE traverserer opad i slægtstræet fra `p_barn_id`; hvis nogen ane == en
af familiens partnere → RAISE.
Begge afvisninger er nødvendige i databaselaget — klient-side-guard alene kan omgås ved
direkte RPC-kald.

**`fetchPersonFamilie` separat fra `redaktionAux`.**
`redaktionAux` sammensætter familie-visningen til display (formaterede listestrenge), men
eksponerer hverken `family_member.konfidens` eller primærnøglerne (`family_id` + `person_id`)
som slet- og konfidens-kaldene kræver. Separat fetch mod `family_member`-tabellen var den eneste
korrekte løsning — omskrivning af aux-kontrakten ville bryde resten af editoren. Analogt med
2C-2a's valg af separat `fetchPersonRelationer`.

**Era-validering: klient-side advar-og-tillad.**
`eraAdvarsel` er en blød advarsel, ikke en hard-reject. Begrundelse: 27 af de eksisterende
familie-links i databasen er historisk inkonsistente (era-fejl fra DAA-parseren) — en
hard-reject ville blokere korrekt redigering af disse poster. Redaktøren modtager advarslen,
bekræfter og fortsætter. Hard-reject forudsætter at alle 27 era-fejl er rettet i basen.

**Live RPC-deploy + rollback-tests + manuel e2e er controller-gated.**
Samme model som tidligere plans: bruger-OK + backup (R/RPostgres) inden DDL kører mod prod.
App-siden er komplet og testet (121/121 jest, tsc rent); RPC'erne eksisterer endnu ikke i prod.

## Plan 2C-2a: redigerbar sektion-relationer — scope + nøgle-valg (2026-06-29)

**Redigerbart scope: kun relation-baserede hverv/godser; familie og kilder read-only.**
Familie (family_member) og kilder (external_id) er udeladt af 2C-2a. Familie-redigering
kræver separat semantik (opret familie-enhed, kobl forælder/barn, håndtér
`family_member.konfidens`) og er udskudt til plan 2C-2b. Kilder (external_id) kræver
opret-flow for nye source-entiteter. Begge deferred = bevidst scope-grænse.

**Separat `fetchPersonRelationer` frem for genbrug af `redaktionAux`.**
`redaktionAux` eksponerer relationer som formaterede listestrenge uden `relation.id`.
Slet-kaldet (`red_slet_relation`) kræver præcist `relation_id`. En separat pagineret
fetch (direkte mod `relation`-tabellen, filtreret på `subjekt_id`) var den eneste
korrekte løsning — genbrug af aux ville kræve en destruktiv omskrivning af aux-kontrakten
der bryder resten af editoren.

**`red_slet_relation` skal FK-ordne evidens-slettelsen manuelt.**
`relation`-tabellen har intet ON DELETE CASCADE til sin evidens: `assertion`, `conclusion`,
`citation`, `note` binder på `(target_type='relation', target_id)` — polymorft, uden FK.
RPC'en sletter i rækkefølge citation → conclusion → assertion → note → relation for at
undgå forældreløse evidens-rækker. (~955 evidens-rækker er knyttet til relationer i nuværende load.)
Løsningen er bevidst SECURITY DEFINER + rolle-gated (anon → P0001) som de øvrige red_*-RPC'er.

**`red_tilfoej_relation` validerer objekt_type og eksistens + dup-guard.**
Validering af `objekt_type` mod tilladt sæt og eksistens af `objekt_id` sker i RPC'en
(ikke i app-laget) — nødvendigt for at undgå FK-violation + meningsløse relationer ved
klientfejl. Dup-guard returnerer eksisterende `relation.id` ved gentagelse (idempotent),
ingen dublet indsættes.

**Live RPC-deploy + rollback-test + manuel e2e er controller-gated.**
Samme model som tidligere DDL-deploys: bruger-OK + backup inden DDL kører mod prod.
App-siden er komplet; RPC'erne eksisterer endnu ikke i prod.

## Plan 2C-1: entitetslister read-only via udvidet buildAux (2026-06-28)
Redaktions-appens Entiteter-tab viste kun personer (2A). 2C-1 gjorde den til en type-menu med
read-only lister over de øvrige entiteter.

**Ikke-oplagte fund/valg:**
- **RPC-fladen er person-centrisk.** Ingen write-RPC for source/organisation/estate/media/coat_of_arms
  → 2C-1 er nødvendigvis read-only; entitets-redigering kræver nye RPC'er (= 2C-3).
- **Datakilde: udvidet `buildAux`, ikke separate fetches.** De fire lister (kilde/org/medie/gods)
  kommer fra de rå arrays buildAux allerede modtager → ingen ekstra fetch. Kun `coat_of_arms` er nyt.
- *Forældet 2026-12-01 (#552): et majorat er en ejerskabsform, der samler gårde med periode — se »godserne ryddes
  op i to niveauer« (#471, 2026-11-26). Kun lagringen i `estate` står ved magt.*
- **`majorat` er ikke en entitet** — det er en `slags` af `estate` (len/stamhus/lensgrevskab) og er
  dermed i gods-listen. (estate.slags er desuden NULL på alle 229 rækker nu.) Promovering til egen
  entitet = fremtidigt model-arbejde (jf. lineage-promoveringen).
- **`coat_of_arms` (våben) FINDES** — Codex fangede en fejlpåstand om at tabellen manglede; våben
  inkluderet.
- **Auth-state-kontrakt:** lister/menu skelner rolle≠redaktion ("Kræver redaktør") fra load
  ("Henter…") — ellers permanent "Henter…" for ikke-redaktører (Codex).

## Plan 2B: separat redaktion-MODEL frem for per-person re-derivation (2026-06-28)
Person-editoren lænede sig på den delte anon-model (893, uden levende) → "ikke fundet" for de 70
levende som 2A nu når. Det oprindelige design var en per-person `fetchRedaktionPerson(id)` der
re-deriverede familie/sektioner.

**Codex-review afslørede at re-derivationen ville DIVERGERE** fra den faktiske logik:
`buildModel` chrono-filtrerer umulige forælder-barn-kanter + vælger første fødselsfamilie;
`buildAux` klassificerer hverv som BÅDE organisation OG `historical_event` med specifik
format/sort. En forenklet re-implementering ville vise andre (flere/umulige) forældre og mangle
hverv ift. publikums-visningen.

**Beslutning: SEPARAT REDAKTION-MODEL.** Load én ekstra fuld model via redaktion-sessionen
(`loadFromSupabase({includePrivat:true})` → `buildModel`), gemt i en adskilt store-slice. Editoren
bruger de EKSISTERENDE selektorer/aux uændret → ingen divergens, pagination gratis (getAll), al
derivation genbrugt. Publikums-faner bruger uændret den offentlige model (ingen GDPR-læk).

**Konsekvenser:**
- To modeller side om side (offentlig 893 / redaktion 963). Lazy-loadet ved rolle=redaktion.
- `AppPerson.privat` tilføjet (toggle-init); `loadFromSupabase` får `includePrivat`-param.
- Narrativ-privat-fix (`fetchPersonNarrativ` = skrive-mål + bevar privat) — `red_upsert_narrativ`
  redigerer første narrativ uanset privat, så prefill skal læse SAMME række.
- Kun køn redigerbart i 2B; familie/sektion read-only (relations-redigering = 2C).

## Plan 2A: separat redaktion-person-fetch + pool-baseret søg (2026-06-28)
Redaktions-appen manglede in-app-navigation til personer (konflikt-køen tom efter kardinalitets-fix,
entitetslister stub) → man tastede URL → web-reload → skrivemode nulstillet. 2A gav Entiteter-tab'en
en person-liste.

**Ikke-oplagt valg: SEPARAT `fetchRedaktionPersoner` frem for genbrug af den delte model.**
Den delte publikums-model filtrerer `privat` ud (`load.ts:103`) OG loades ved boot som anon (kun
offentlige). Genbrug ville enten skjule levende/private for redaktøren ELLER (ved reload-med-private)
lække dem til publikums-fanerne (samme model). Separat fetch (RLS-gated, inkl. levende/privat) holder
GDPR-grænsen ren. Verificeret: redaktion ser 963, anon 893.

**Konsekvenser:**
- `buildSearch` → pool-baseret `searchPool` (DRY; publikum + redaktion deler søg/alfabet/sort-logik).
- Pagination obligatorisk (`getAll`/`.range`) — PostgREST capper ved 1000 lydløst (Codex 2A H1).
- `RedPerson.born` direkte fra visning_foedt, ikke aar-strengen (ellers dødsår-som-fødeår, Codex 2A M1).
- Tag på liste-rækker = `levende || privat` (de 70 skjulte er levende, ikke manuelt-private).

## Fact-kardinalitet: flere facts pr. (person, faktatype) er korrekt, ikke konflikt (2026-06-28)
Bruger-feedback under live-test: person 199 viste kun 1 titel, og konflikt-køen flagede
"6 uenige titel-værdier". Data-tjek: personen har **6 separate titel-facts** (kammerjunker,
konferensråd, kammerherre, gehejmeråd, gehejmekonferensråd, landråd i Holsten) — alle
legitime titler båret gennem livet, ikke konkurrerende påstande om samme forhold.

**Beslutning: en person kan have N facts af samme faktatype, og det er den korrekte model.**
Konsekvenser, rettet:
- **`red_konflikt`-view:** grain ændret fra `(person, faktatype)` til **pr. fact** — ægte
  konflikt = >1 distinkt assertion-værdi INDEN FOR ét fact (to kilder uenige om samme forhold).
  Efter rettelsen: 0 konflikt-rækker i nuværende load (alle facts har én oplysning) — den
  gamle kø var 100% falske positiver.
- **`joinEvidence` / person-editor:** `PersonEvidence.felter` er nu `Record<felt, FeltEvidens[]>`
  (liste pr. felt). Editoren viser ét kort PR. FACT under en felt-overskrift (titel → 6 kort).
  Tidligere overskrev `joinEvidence` pr. felt → kun det sidste fact var synligt.

**Write-side (løst 2026-06-28):** to nye RPC'er adskiller de to operationer som
`red_upsert_fakta`'s find-or-create blandede sammen:
- `red_tilfoej_oplysning(p_fact_id, …)` — operation A: ny oplysning til ET specifikt fact
  (per-kort "+ Tilføj oplysning"). Rører ikke conclusion (kandidat; vælg med red_set_konklusion).
- `red_opret_fakta(p_subjekt_type, p_subjekt_id, p_faktatype, …)` — operation B: ALTID nyt
  distinkt fact (sektion-knap "+ Ny titel"). Tillader flere facts pr. faktatype.
`red_upsert_fakta` (find-or-create) beholdes for R-load/bagudkomp, men UI bruger den ikke mere.

## Redaktions-UI: vertikal kerne-skive + 3 ikke-oplagte DB-valg (2026-06-27)
Redaktør-appens UI bygget som **vertikal kerne-skive** (dashboard + person-editor + konto +
3 sheets), ikke hele handoff-designet. Entitetslister, generisk record-editor, opret-flow og
relations/sektion-redigering udskudt til plan 2 — kerne-skiven validerer hele evidens-skrive-stien
end-to-end hurtigst. Køn-editor + familie/sektion-visning også udskudt (spec §6.2 ikke fuldt
indfriet; bevidst nedskaleret, bruger-godkendt).

**Tre ikke-oplagte DB-valg (Codex-review fangede dem som spec-fejl før impl):**
1. **`red_konflikt`-view kræver `security_invoker=true`.** Et alm. PostgreSQL-view kører med
   ejer-rettigheder og **omgår RLS** på fact/assertion → ville lække private personers konflikter
   til anon/medlem. security_invoker arver kalderens RLS. (GDPR, invariant #8.)
2. **Redaktion-read-RLS er nødvendig, ikke valgfri.** Den eksisterende `auth_read`-policy skjuler
   private rækker for ALLE authenticated. Uden en redaktion-specifik policy ville en redaktørs egen
   privat-toggle gøre personen usynlig for hende selv ved næste re-fetch (kan ikke ophæves). Løst med
   policy gated på `current_rolle()='redaktion'` (ikke `using(true)` — bevarer medlem-GDPR-laget).
   **Konsekvens:** en redaktør har fuldt indsyn i ALLE nulevende — bevidst privacy-udvidelse for rollen.
3. **Slet-advarsel skal hente indgående OG udgående relationer.** `red_slet_person` sletter
   relationer hvor personen er subjekt ELLER objekt, men app-modellen (`load.ts`) henter kun subjekt.
   Egen `red_slet_person_preview`-RPC spejler RPC'ens slette-logik 1:1, så advarslen ikke underrapporterer.

**Blød/mutabel assertion bevaret** (arvet fra 2026-06-26-spec): redigér=UPDATE, slet=DELETE bryder
invariant #1 (uforanderlighed), men er bevidst PoC-valg m. reversibel migrationssti i RPC-kroppen.

## Slægtslinje promoveret til entitet `lineage` — (a) nu, (b) senere (2026-06-23)
Linjer var bare et `linje`-label på `person_external_id`. Et label kan ikke bære navn,
våben, adlingsdato eller forgrening. CLAUDE.md §9 + datamodel-oversigt §5 forhåndsgodkendte
en promovering ("kan promoveres hvis branch-niveau-udsagn ønskes"); behovet for navne
(og i andre slægter: linjer der adles → nye adelsfamilier) udløser den.

**Valg: minimal entitet nu, ikke fuld udbygning.** `lineage` oprettes med kun
`(id, source_id, kode, navn)` — trin (a), navngivning. Bevidst IKKE bygget endnu:
`parent_lineage_id` (forgrening), `status`, `fact subjekt_type='lineage'` (adling/floruit/
alternative navne m. evidens), `relation` til våben/kilde/person. Det er trin (b).

**Hvorfor det ikke bryder invariant #2** ("nye behov = rolletyper, ikke tabeller): en
linje er en ny *slags ting* med egen identitet, ikke en ny måde at forbinde på. Label-
løsningen brød netop sammen ved "adlet gren → ny familie".

**Hvorfor (a) ikke maler os i et hjørne:** (a) skaber SAMME tabel som (b) bruger, bare
med færre kolonner. (b) er ren `ALTER ADD COLUMN` + nye relationer — nul rename, nul
data-migration. Det rå `linje`-token på `person_external_id` bliver liggende som join-nøgle
og proveniens (mapper til trykt side). Backfill udleder `source_id` fra data, så den binder
til den faktiske DAA-source uanset id. App falder tilbage til `Linje {kode}` hvis navn mangler.

## boern udledes deterministisk; boern.linje er IKKE JSON-linjen (2026-06-17)
Børne-referencer ("3 børn: Tiende slægtled, II, nr. 31-35") parses deterministisk i
`validate.py` (`derive_boern`), ikke af LLM-trinnet — LLM'en missede dem systematisk
(Codex-udtræk: kun 38/123 fanget). Teksten er regulær; deterministisk kode er fejlfri.

**aegteskaber-udtræk er stadig LLM (åben):** Modsat boern parses ægteskaber af
LLM-trinnet — og det misser ~9% (26/288 poster har "Gift" i narrativ men tom
`aegteskaber`, fx V-106 Christian Benedictus' ægtefælle Sophie Pauline Schjær).
Børn loades alligevel (deterministisk boern), men deres familie får ingen partner.
**Anbefalet fix:** løft ægteskabs-klausulen til deterministisk parsing i `validate.py`
(som boern). Klausulen er regulær ("Gift [dato] [sted] med Navn (F.: forældre),
* fødsel, † død") men rigere end boern (ordinaler, 1°/2°, skilsmisse, b.v.,
ægtefælle-forældre) → mere regex-arbejde. Ikke implementeret.

**Kryds-gren-tvetydighed (åben):** Romertallet i børne-ref ("…, II, nr. 31") er bogens
INTERNE gren-tæller i slægtleddet, IKKE JSON-linjen (I-V). Det matcher JSON-linjen ~85%,
men `nr` genbruges på tværs af 133 linjer, så i 145 tilfælde findes barn-nr i BÅDE
"stated" og forælder-linje. Loaderen (`load_daa.R`) vælger stated først → 97 verificerede
fejl (stated-kandidat historisk umulig, hundreder af år fra forælder), 38 ægte kryds-gren
(stated korrekt), ~10 uklare. **Anbefalet fix:** era-baseret tie-break — afvis stated hvis
kandidatens fødselsår er >80 år fra forælderens; ellers behold stated. Påvirker kun ældre
linjer I/III (Reventlow-hovedlinje V er entydig). Ikke implementeret endnu.

## Import: DAA-PDF først, TNG kun enrichment (2026-06-15)
Databasen bygges fra den trykte DAA (autoritativ, kohærent kilde), ikke fra TNG-dumpet
(25k personer, blandede tredjeparts-kilder → ville forurene grundlaget). TNG bliver
senere "flere påstande fra en svagere kilde"; konklusionslogikken foretrækker DAA.
Hver DAA-udgave = én `source`; identitetssammenkædning pragmatisk i PoC.

## Selektiv struktur — kun genealogisk rygrad (2026-06-16)
Rygrad = navn/titel/fødsel/dåb/død/begravelse/floruit/ægteskab/forældre-børn/godser/
adling/dekoration. **Erhverv + uddannelse er IKKE rygrad** — de ligger i prosaen
(narrativ for nummererede personer; bio-note for ægtefæller uden post). Begrundelse:
de forbinder ikke entiteter og driver ikke træet (§6). Overvejet/forkastet: strukturere
karriere som fakta for alle (kræver dyrt re-udtræk, lille genealogisk gevinst).

## Titel ≠ navn; flere navne-former = påstande (2026-06-16)
Titel ("Greve") er eget `titel`-fakta, aldrig bagt ind i navnet; display komponerer.
Samme person nævnt flere steder = flere navne-påstande; konklusion vælger kanonisk.
Relative datoer (s.å./s.m.) opløses til ISO ved udtræk, rå tekst bevaret.

## Bulk-insert frem for row-by-row (2026-06-16)
Loaderen akkumulerer i hukommelsen og skriver per tabel med dbAppendTable/COPY i
FK-rækkefølge. Row-by-row over session-pooleren var både langsomt (30+ min) OG
skrøbeligt (forbindelsen droppede → rollback). Bulk = ~14 sek + kort transaktion.

## Load-laget som deterministisk normaliserings-trin (2026-06-16)
Kategoriserings-/dedup-regler (estate-dedup, child-linje-fallback, akademisk-grad-
klassificering) anvendes ved load på hele datasættet i én 14-sek reload — frem for
dyrt LLM-re-udtræk. Udtrækket fanger rå-værdien; loaderen pålægger struktur.

## Model-tier: Sonnet til udtræk; Haiku afprøvet (2026-06-16)
Sonnet til stamtavle-udtræk (klarer tredjeparts-fælder, dense biografier). Haiku
testet: rammer genealogisk rygrad tæt, men taber på klassifikations-nuancer (karriere
vs embede) og er flakier. Forkastet for fuld kørsel efter clobber-fejl; egnet til
billig broaden HVIS isolerede output-mapper + terse output.

## Identitetssammenkædning: `samme_som`-relation + collapse i app (løsning A) (2026-07-02)
Samme fysiske person kan optræde som FLERE person-poster: (a) slægtslinje-
grundlæggere står i DAA to gange (oprindelses-linje + som rod af egen linje, fx
Conrad de Reventlow III-58/V-1, Detlef IV-1/III-104); (b) indgiftede der har egen
slægt et andet sted (fx Beke Ahlefeldt-Laurvig: ægtefælle-stub i Reventlow NU,
barn af Julius Ahlefeldt i kommende Ahlefeldt-import).

**Valg: LINK, ikke merge.** En `samme_som`-relation (person→person, evidenslag)
forbinder posterne; begge DB-rækker bevares (proveniens + fortrydbart, datamodel
§9). Frontend COLLAPSER dem via traversal → brugeren møder ÉN person (én søgetræffer,
én person-visning der samler begge posters fakta/relationer, én knude i
slægtskabsfinderen). Applied durabelt i post_load_fixup.R (reload-sikkert, opslag på
linje/nr). Samme mekanisme dækker begge tilfælde — men betydningen adskiller sig:
grundlægger = redundant dublet at skjule; indgiftet-med-egen-slægt = én person i TO
slægter, hvor collapse tegner selve kryds-slægt-broen ("er vi i familie?").

**Status (2026-07-02): frontend-projektionen IMPLEMENTERET (web+mobile).** Ren funktion
`collapseSameAs` folder de linkede poster til én kanonisk FØR `buildModel` (motoren urørt),
valideret + reversibel (karantæne ved konflikt). Se changelog + `docs/reviews/16`+`17`.
Dual-reviewet (Claude+Codex); empirisk valideret mod prod (Conrad/Detlef folder rent).

**Udestår:** (1) Automatisk detektion i skala via crosswalk/matching når nye slægter
importeres (manuel linking kun til få kendte tilfælde nu; crosswalk er for støjende til
bulk uden injektiv matcher). (2) Kryds-slægt-broer (Beke-typen) — kræver server-side
privacy-klasse før de kan foldes i publikums-web/mobile (spec §9). (3) Manuel skærm-
verifikation (Expo-simulator + web-browser).

## Reload-strategi + durable post-load-fixup (2026-07-02)
DAA-basen genindlæses med `load_daa.R --reset` (fuld TRUNCATE+rebuild), IKKE append
(append dublerer hele basen — id'er allokeres fra MAX(id)). RESET-guarden afviser dog
`--reset` mod en base med redaktionelle `change_set`-rækker; `--force-reset` tilsidesætter
bevidst (sletter dem). **Læring fra data-tab-hændelse (2026-07-02):** en TRUNCATE CASCADE
rammer også `profiles`/`lineage`/`suggestion` (FK-kaskade), og enhver hånd-applyet live-edit
(lineage-navne, redaktør-profiler, `samme_som`-links) går tabt ved næste reload. Derfor:
efter-load-korrektioner der ikke bor i loaderens automatiske pipeline SKAL ligge i et
committet, idempotent `post_load_fixup.R` med par-/entitets-opslag på reload-invariante nøgler
(linje/nr, ikke person-id). Alternativ (differentiel upsert-loader der bevarer redaktionelt
arbejde) er afvist for nu — større arbejde, egen OpenSpec. **Verificeret:** reload → 922
personer, TNG-QA manglende links 125→10.

## TNG-funktionalitet: prioritering af backlog (2026-07-03)

Efter fuld gennemgang af familiens TNG-dump (`jr_tng_reventlow.sql`, se
`docs/tng-reventlow-analyse.md`) er fire opfølgningspunkter prioriteret:

- **DNA-slægtskabsdata: AFVIST**, ikke udskudt. Ingen ny tabel/faktatype/relation
  til Y-DNA/mtDNA/centiMorgans/DNA-matches bygges, selvom familiens TNG rummer 20
  reelle test og "er vi i familie?" er kernefunktionen. Fravalgt af bruger uden
  begrundelse påkrævet — lukker sagen, ingen genåbning uden eksplicit ny anmodning.
- **Foto/medie-rigdom (region-tagging à la Facebook-tagging, albums, event-scoped
  medielink, geokodning+proveniens på medier): UDSKUDT SAMLET.** Ønsket, men skal
  designes som én sammenhængende medie-arkitektur-beslutning, ikke fire spredte
  enkelt-features. Ingen implementering før den samlede session.
- **Gemte rapporter/smart-lister: NÆSTE FOKUS.** *(Afløst: blev aldrig bygget; genimportprogrammet (model 2,
  2026-08-25) overtog prioriteringen. Udskudt, ikke afvist — markeret ved review 2026-10-27, 1a-14.)* TNG-familien har 193 reelt brugte
  brugerdefinerede lister — det eneste §7-punkt med både stærk evidens for værdi OG
  eksplicit bruger-interesse nu. Implementeres som parametriserede forespørgsler i
  app-koden (ikke TNG's rå `sqlselect`-tekstfelt — SQL-injektions-mønster).
- **Navnekomponentering (adelspartikel "von"/"af", jf. TNG `lnprefix`): UDSKUDT.**
  Ikke afvist, men ingen ændring af navne-som-fri-tekst-i-assertion før videre
  overvejelse.

**Nyt, ikke-designet krav rejst i samme samtale: flersproget stamtræ** (tysk,
svensk, norsk, engelsk). Ikke en del af TNG-analysen — et selvstændigt fremtidigt
scope-punkt. Rejser ubesvarede spørgsmål (UI-i18n vs. indholds-i18n; hvor
oversættelse lander i evidenslaget; hvad der sker med `narrative`s ordret-prosa-
invariant på tværs af sprog) der kræver egen brainstorm, ikke besvaret her. Se
`docs/tng-reventlow-analyse.md` §8.

## Generation som kolonne, ikke fact; hul-reparation skriver aldrig (2026-07-05)

- **Slægtled = strukturel bog-koordinat pr. udgave** (som `nr`/`linje`), IKKE en omstridt
  påstand → plain kolonner på `person_external_id`, ikke evidenslag. Følger præcedensen
  `lineage.slaegtsnavn` (bevidst kolonne-ikke-fact). To tal fordi bogen selv nummererer
  dobbelt ("Første (tolvte)"): lokalt i linjen + gennemgående gennem moderlinjen.
- **Fallback-ringen er en ren read-time projektion.** En generations-nabo er en UBEVIST
  kandidat; at vælge den re-ankrer (navigation), og der oprettes ALDRIG en `relation`-kant.
  Fail-closed founder-hop (præcis ét moderlinje-mål, ellers ingen ring) frem for at gætte.
  Dual-review bekræftede invarianten på begge platforme.
- **Join-nøgle `(source_id, linje, nr)`** — `nr` resetter pr. gren (ikke globalt); NULL-linje
  karantænes. Backfill fail-closer på tvetydigt source-valg (TNG-source id 2 har 0 Roman-linjer,
  så DAA-source 1 resolves entydigt).

## Mediehåndtering: dokumenter/PDF/tekst-transskription — samme fundament, egen fase (2026-07-19)

Bruger-rejst behov: indscannede kilder (PDF/scanning, fx avisartikel om en person) +
artiklens rå tekst til læsbar visning/søgning; teoretisk også lyd/video.

- **Besluttet: samme media-system, IKKE et separat dokument-system.** `media` er
  allerede format-agnostisk (`mime_type`/`byte_size`/`slags`; vocab har `'scanning'`;
  `bredde`/`hoejde` nullable), og hele forvaltningsapparatet (rettigheds-workflow,
  gating, blødt slet/genopret, versionering, filside, bibliotek/køer) er
  format-neutralt — et separat system ville duplikere det hele. Kun klient-laget er
  billede-specifikt (variant-pipeline, Lightbox, `accept="image/*"`).
- **Transskription = narrativ-på-media** (`narrative` er allerede polymorf) —
  Wikisource-mønsteret: scanning + fts-søgbar læsetekst koblet 1:1. ⚠ Egen
  GDPR-designrunde påkrævet før implementering: tekst om (potentielt levende) person
  skal arve mediets afbildet-gating fail-closed.
- **Tilføjet som fase 5** i mediekonceptet (`docs/design/2026-07-19-mediehaandtering-robust-koncept.md`
  §4.8 + §9); uafhængig af fase 3–4. Lyd/video: kun "døren åben" (mime_type bærer
  dem), intet bygges før konkret behov.
- **Eneste konsekvens for fase 2 (biblioteket), indskrevet i spec'en:** defensiv
  rendering — ikke-billede-mime/manglende thumb → dokument-ikon, aldrig knækket
  thumbnail; udeladt af Lightbox.

## Levende feed fase 4 (LLM-assist): udskudt, ikke annulleret (2026-07-20)

Fase 3 (minihistorier & redaktionel styring) er kode-komplet på `main`. Fase 2+3-
skemaet (`haendelse`/`story`/`story_kilde`/`feed_pin`) blev deployet til prod samme
dag (se sektionen nedenfor) — men det ændrer ikke fase 4-vurderingen: Fase 4
("Foreslå historie"-Edge Function + proveniens, koncept §8+§10) sættes bevidst i
bero før spec-arbejdet påbegyndes.

- **Begrundelse:** PoC-korpusset har for få kilder indlæst til at LLM-assist giver
  reel værdi endnu, og scopet (Edge Function, kontekst-sammensætning på tværs af
  udgaver, proveniens) er for detaljeret at kaste sig over nu.
- **Ikke tabt arbejde:** rammen ligger allerede i koncept §8 (teknisk ramme) og
  fase 3-design §12, som bevidst efterlod ○b (hændelses-gruppering på tværs af
  udgaver) og ○c (skal `historie`-kort vise AI-oprindelse) åbne til fase 4. `story`
  har allerede `llm_model`/`llm_promptversion`/`llm_naar`-kolonner (forward-compat,
  ingen ny migration nødvendig ved genoptagelse).
- **Genoptages** når kilde-korpusset er vokset nok til at hændelses-mængden
  retfærdiggør redaktionel LLM-hjælp — ingen fast dato.

## Levende feed fase 2+3 prod-cutover: skema nu, hændelsesudtræk senere (2026-07-20)

Bruger vil have fase 2 (`haendelse`) + fase 3 (`story`/`story_kilde`/`feed_pin`)-skemaet i
prod. Fase 2's offline LLM-hændelsesudtræk (narrativ → `haendelse` via `daa-haendelser`-
skillen) er derimod aldrig kørt — hverken lokalt eller mod prod.

- **Besluttet: adskil skema-deploy fra dataudtræk.** Skemaet (tabeller/RLS/RPC'er) kræver
  ingen LLM-kørsel og er harmløst tomt — feed-motoren degraderer bevist gracefult til
  fase 1-adfærd (`packages/feed/src/pool.ts:32-44`), og `story` kræver ikke et
  `haendelse_id`-anker. Runbook:
  [`levende-feed-fase2-3-runbook.md`](levende-feed-fase2-3-runbook.md).
- **Opdatering samme dag:** skemaet blev deployet til prod 2026-07-20 — ikke via den
  forberedte `psql`-runbook, men direkte via Supabase MCP fra en parallel session
  (`docs/database-current-state.md` §3). Bundlingen med mediehåndtering fase 1+2 (næste
  punkt) indtraf som forudsagt. `db-rollback-fase2.sql`/`db-rollback-fase3.sql` fra
  runbooken er stadig relevante som rollback-beredskab.
- **Hændelsesudtrækket udskydes fortsat bevidst**, samme begrundelse som fase 4 (PoC har
  for få kilder til at retfærdiggøre en LLM-batch-kørsel over hele korpusset endnu) — men
  noteret eksplicit som en kommende opgave, ikke annulleret.
- **Bifund:** `db-migrations.sql`/`db-rls.sql` er monolitiske kumulative filer, så en
  fase 2+3-cutover bundler mediehåndtering fase 1+2-skema (samme filsektion, interleaved) —
  se runbookens ⚠-afsnit.

## Replay-dagen: fire beslutninger fra første ægte prod-replace (2026-07-31)

Hele replay-kæden (design → implementering → to skarpe prod-kørsler) landede på én
dag. Fire beslutninger med varig virkning:

- **De 48 unummererede genbruger identiteter — mint kun for beviseligt identitetsløse.**
  Sols fail-closed-stop afslørede at de "48 nye" stamfædre/oversigtsposter allerede
  havde parkerede registeridentiteter (legacy-lokatorer). Mint ville have skabt
  dublet-identiteter; i stedet om-nøgledes lokatorerne (#120-mønstret). Alternativet
  (mint + senere sammenlægning) blev forkastet: registerprincippet er "id mintes ÉN gang".
- **Strukturelle bortfald tombstones IKKE før prod-oprydning.** De 23 legacy-identiteter
  hvis person i v2 ligger i samleposter forbliver AKTIVE som "bortfaldne" — replace-
  designet lader bortfaldne bestå urørt, mens tombstone ville udløse loaderens
  tombstone-guard og blokere alle fremtidige replaces indtil prod-personerne er
  håndteret. Tombstone + oprydning er en senere samlet redaktionel operation.
- **Kildetekst-strategi for 1939: struktur fra raw, prosa fra Calamari.** De unummererede
  poster kan kun findes i raw.txt (centreringsinfo); Calamari-teksten giver bedre
  narrativ-kvalitet. build_1939_v2 kombinerer (415 Calamari / 131 raw) med krydstjekket
  match — hverken ren-raw eller ren-Calamari kunne levere begge dele.
- **Ny-klassen i --replace (replay-udfald 4).** Registerkendte record_keys uden
  prod-person oprettes ad append-vejen; hullet-guarden består for nøgler uden hverken
  prod-person eller artefaktpost. Aktiveret af mint-arbejdet; sol-reviewet GO.

Driftslæring: delt-workdir-racen ramte igen (anden session skiftede branch under en
kørende terra-batch) — stoppet, karantænet, genkørt med selektivt valideret genbrug.
Parallelle sessioner bør bruge git worktrees.

## Union-redigering + identitets-invarianter (2026-08-01)

- **`red_slet_union` bygget og derefter droppet.** Funktionen krævede referentiel
  integritet i en model der bevidst ikke har fremmednøgler på polymorfe referencer.
  Hver rettelse skubbede kravet videre ud: rækkelås → ni tabellåse → en fælles
  låseprotokol på tværs af loadere og RPC'er. Og racet kunne ikke lukkes med låse
  overhovedet — en ventende `red_suggest` fortsætter EFTER sletningens commit.
  Værdien var samtidig nær nul: de 15 mor-løse 1939-skaller kan **ikke** slettes
  alligevel, fordi bogens oprindelige forældrepåstande peger på dem (familie 726 er
  refereret 14 steder). Skallerne er ikke affald, men evidens der har mistet sin krop.
  Alternativet (byg en tombstone-/valideringsmekanisme) er selvstændigt arbejde.
- **Invarianter i triggere, ikke i RPC'er.** To-parts-loftet og identitets-guardsne
  ligger på `family_member` og `relation`, ikke i `red_tilfoej_partner`. En RPC-tælling
  dækkede hverken fortryd-stien (`_version_upsert_row` skriver rækker direkte tilbage)
  eller samtidige kald. Samme begrundelse som `enforce_samme_som_invariants` i sin tid.
- **Håndhævelsen skal være symmetrisk.** "Alias tilføjes som part nr. 2" og "to parter
  linkes bagefter som samme person" giver samme forbudte sluttilstand; med kun én guard
  afhang udfaldet af redaktørens klik-rækkefølge. Begge veje er nu spærret, i hver sin
  trigger.
- **`samme_som`-rolle og -endepunkter er uforanderlige.** Ændring kræver slet+genopret.
  Evidensen hænger på relationens stabile id, så en `UPDATE` ville genbruge en gammel
  kildehenvisning til en ny identitetspåstand. Alternativet (en `OLD`-ekskluderende
  graf-guard på UPDATE) blev forkastet: det ville tillade at en påstand skifter mening
  uden at skifte identitet.
- **Krydsracet mellem de to triggere er BEVIDST ikke lukket.** Advisory-låsen der ville
  lukke det inverterede rækkefølgen mod `load_daa.R` (loaderen tager EXCLUSIVE på
  `relation` og flusher `family_member` først, mens `red_samme_som` holder advisory-låsen
  og venter på `relation`) — en ægte deadlock-cyklus der kan abortere en hel load.
  Cyklussen kan ikke omarrangeres væk. Fuld lukning kræver BEGGE dele: låsen i
  `load_daa.R`/`load_presens.R`/`post_load_fixup.R` før deres `LOCK TABLE`, OG i
  partner-triggeren. Restrisikoen kræver to samtidige transaktioner og fanges bagefter
  af projektionen som karantæne, ikke som stille korruption — samme single-writer-
  antagelse som `red_tilfoej_barn`s cyklus-tjek allerede hviler på.

Review-læring: otte adversarial Codex-runder, og fundene skrumpede først da en
**funktion blev fjernet**, ikke da endnu en guard blev tilføjet — at droppe
`red_slet_union` lukkede tre HIGH på én gang. To gange rettede en Codex-rettelse ét
problem og skabte et nyt (alfabetisk låseorden inverterede projektets kanoniske orden;
advisory-låsen gav deadlock). Peer-review er ikke monotont forbedrende. Og
`get_advisors(security)` fangede efter deploy noget ingen af de otte runder så: to nye
`SECURITY DEFINER`-trigger-funktioner stod åbne for `anon` via Supabases default-grants.
Codex læser SQL; advisoren læser den kørende bases ACL.

## Grænsekontrollen ligger før materialisering, og massebekræftelse er droppet (2026-08-08)

**Placering.** Grænsekontrollen kræver eksakte, hash-låste spænd og skal ligge før
materialisering. Begge betingelser er opfyldt straks efter forankringen, så kontrollen
lægges der — ikke efter komponeringen, hvor en ugyldig rettelse er dyrere at kassere.
Efter materialisering er teksterne påstande, og påstande overskrives aldrig (invariant 1).
Første udgave hævdede at der kun fandtes ét muligt sted; det holdt ikke.

**Afløsning af accepteret evidens er forbudt i dag, og guarden skal ikke løsnes.**
`compose_human_evidence_bundle()` afviser at menneske-evidens erstatter en entry med
kandidater eller positiv proveniens. En grænserettelse ER en sådan erstatning, så fase 2
kræver én navngiven, autoriseret afløsningsoperation med eksplicit invalideringsgraf —
seks punkter, herunder stikprøve/audit og op til tre incidente grænser, fordi en flytning
ændrer begge nabospænd. Kandidat*formatet* kræver derimod ingen ny evidensart; det er
producent-neutralt. Formatet rakte, operationen manglede.

**Massebekræftelses-bunken er fjernet.** Den lovede at et hul var positivt bevist tomt,
herunder at der ikke var et trykt hoved i rå OCR's modsvarende stykke. Men det modsvarende
stykke findes ikke: et menneskeforankret Calamari-spænd er et delspænd inde i en
forekomst, mens dets `raw_structure_bridge` dækker hele den parrede rå-forekomst. **Målt:
0 af 352 forankrede spænd er spændpræcise; 349 er delspænd; kun 110 har en rå-bro.** Rå-
vinduet begyndte derfor at læse for sent i hvert enkelt tilfælde. Valgt løsning: drop
bunken, alle 446 grænser til individuel vurdering. Rå-kontrollen er ikke slettet men
**vendt** — et positivt fund er troværdigt, fraværet af et fund beviser intet — så den er
nu signalet `hoved_i_raa_ocr`. En spændpræcis kontrol via `align_renditions` er
forudsætningen for at genindføre en bunke. Afvist: at portere på Calamari alene, fordi det
er præcis den fejlmåde designet findes for.

**Revision 0 i fase 1 er tilsigtet.** Grænse-id bærer et revisionsnummer, men fase 1
ændrer aldrig et spænd, så der findes ingen anden revision. Bumpning og forældrekæde bygges
i fase 2 sammen med afløsningen. Reviewet kaldte det en spec-fejl; afgjort at planen gælder.

**Dagens gennemgående fejlmønster: fravær af bevis læst som bevis på fravær.** Otte
tilfælde. Sidemodellen der talte sider i stedet for at slå dem op; porten der kaldte et
ukontrolleret hul tomt; en opsummering hvor `har_broedtekst=0` slap igennem; et
injektivitetskald der udregnede sin egen godkendelseshash og dermed gjorde kontrollen
indholdsløs; et rå-OCR-vindue der ledte i den forkerte tekst; søskendegrupper bygget kun af
spænd-ejere, så `slugt_hoved` fyrede **0 gange** i et datasæt med fire kendte grænsefejl; en
tom kasse i UI'et der læstes som frikendelse; og kontekst der rakte ud over spændets kant
uden nogen markering. Fælles: koden bestod sine tests, fordi testene fodrede den med
sandheden. **Nul er et signal** — et signal bygget til en kendt fejl, der aldrig fyrer, er
et resultat om koden, ikke om dataene.

**Testværn skal måle egenskaben, ikke teksten.** Task 8's tests hævdede at de rigtige
strenge stod i den genererede HTML; filen var alligevel uparsebar, fordi generatoren skrev
`";\\n"` i stedet for et linjeskift — blank side, fundet af brugeren efter otte tasks, tre
reviews og en fix-bølge. Begge generatorer har nu en test der **parser** scriptblokken med
`node --check`, mutationstestet ved at genindsætte fejlen. Og gaten for det delte UI-modul
var **tallet 88**, ikke "grønne tests": et tal fanger en adfærdsændring som en farve skjuler.

**Delegering til Codex: arbejdsdelingen blev omvendt af sandkassen.** Delegaten kan ikke
committe (`index.lock` nægtet) og har ingen PyPI-adgang, og runtimen kører kun én opgave ad
gangen — et parallelt dispatch afvises, og en død proces kan efterlade en forældet
"kører"-lås der blokerer alt. Arbejdsdeling: delegaten skriver kode og tests, kontrol-
sessionen kører testene og committer med delegaten navngivet.

**ACL-ændringer afgøres af kalderens sikkerhedskontekst, ikke af funktionens egen.** Når
sikkerhedslinteren flager en `SECURITY DEFINER`-funktion som kaldbar af `anon`, afhænger det af
**kalderen**, om grantet kan fjernes: kaldes den kun inde i en anden `SECURITY DEFINER`-funktion,
kører det indre kald som ejeren, og `anon` kan undværes; kaldes den fra en RLS-politik eller en
`INVOKER`-funktion, kører kaldet som kalderens rolle, og et `revoke` lukker fladen fail-closed i
stedet for hullet. `media_synlig_anon`/`media_synlig_auth` er netop **ikke** DEFINER, hvilket er
let at overse, fordi alt omkring dem er det. Derfor blev `family_offentlig` lukket med et rent
`revoke`, mens `media_afbilder_skjult` og `media_id_for_object` kræver en indkapsling i én
DEFINER-funktion plus omskrivning af storage-politikkerne. Fravalgt: at fjerne grants efter
linterens liste alene — det ville have slukket billedvisningen for uindloggede.

**Forbrugersøgning skal omfatte projektets egen SQL-suite.** Før en ACL-ændring blev der søgt
efter forbrugere i `web/src`, `mobile` og `packages` — nul træf blev læst som "ingen". Men
`db-verify.sql` kaldte selv `family_offentlig` som `anon`, og tre CI-jobs faldt på den ene
linje. Prod tog ikke skade, alene fordi db-verify aldrig køres mod produktion (#198). Søg altid
også i `db-verify.sql` og `tests/sql/`. Testen blev rettet til at efterprøve den nye kontrakt
frem for at blive gjort tavs: gatens logik som ejer, anons faktiske vej gennem
`entitet_offentlig`, og at det direkte kald nægtes — den sidste påstand fanger et fremtidigt
genudstedt grant i CI i stedet for i prod.

**Sletning kræver måling først (global arbejdsregel, indført 2026-09-19).** En egenskab ved
*noget andet* — branch merget i main, nyere fil findes, git kender den ikke — er aldrig bevis
for, at indhold er undværligt; `.gitignore` er netop listen over, hvor de to ting ikke falder
sammen. Indholdet skal måles og vises i samme besked som forespørgslen, artefaktets navn slås op
i de store memory-filer, og reversible skridt foretrækkes: omdøb til `slet_<dato>__…` med frist
frem for `dropdb`, flyt til karantæne frem for `rm -rf`. En arbejdsmappe fjernes aldrig, mens en
agent kan arbejde i den. Baggrund: en oprydning 18/9 slettede et fredet prod-dump og var ved at
slette 4.4's restore; se changelog 2026-09-19.
