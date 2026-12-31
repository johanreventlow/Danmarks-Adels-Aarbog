# Sletning af bogens tekst fra en præsensliste — design (B1, #883)

Status: under bygning lokalt; intet er i prod. Afsnit 3, 5 og 8 er **ændret 2026-12-26** efter et uafhængigt review af den første udgave: den fandt tekst ved at sammenligne ord. Derfor kunne
navne blive stående uden besked, andres tekst blive dækket, og en person i seks lister tage 125 sekunder.

**Beslutning bag:** projektejeren valgte 2026-12-25, at bogens tekst fra en præsensliste skal kunne slettes sammen med profilen, og at det bygges før den første import (`docs/decisions.md`).
Opgaven er B1 i [planen](../plans/2026-12-25-praesenslister-tillaeg.md) og bygger oven på [den fulde personsletning](2026-11-14-fuld-personsletning-design.md).

**Rækkefølge:** B1 rører ikke de funktioner, Bardenfleths gren (PR 901) ændrer, efter en gennemlæsning af grenens funktionsnavne. Den venter derfor kun på 7b's første import.

**Roadmap:** tillægget (#883) er næste mål efter 7b's første import. B1 er en forudsætning for det: uden den må ingen liste importeres.

## 1. Hvad der skal ske

En redaktør sletter en person helt, som i dag. Bagefter kan heller ikke bogens tekst om personen læses noget sted i databasen, når teksten kommer fra en præsensliste. Andre personer
i samme post beholder deres profil og deres oplysninger.

Det skal også virke for en person, der **står i listen, men ikke har en profil** hos os, fx fordi kortet blev afvist. Teksten er der jo stadig.

## 2. Løsningen: teksten dækkes, rækkerne bliver

Hvert tegn i teksten om personen erstattes af `█`. Rækken, dens nøgler, sidetal og tegnpositioner er uændrede.

| Mulighed | Vurdering |
|---|---|
| **A. Dæk teksten med lige så mange tegn** | **Valgt.** Alle positioner passer stadig, også for de andre i samme post, og ingen fremmednøgle rammes. Kan kontrolleres af databasen: en ændring må kun *dække*, aldrig skrive nyt |
| B. Slet rækkerne | Fravalgt. En post holdes af omtaler, fortolkninger, klausuler og placeringer, også andres. Enten mister ægtefælle og forældre deres kilde, eller også skal hele kæden skrives om |
| C. Gem aldrig teksten, kun en kontrolsum | Fravalgt. Så kan en redaktør ikke se, hvad en påstand bygger på, og kæden kræver teksten |
| D. Hold teksten ude af godkendelser og hændelser fra starten | Fravalgt som løsning alene: de fælles skrivere sammenligner godkendelsen med det, der skrives, og 7b bruger dem. Tillæggets **egne** nye skrivere må ikke lægge bogtekst i deres hændelser (regel til B4 og B5) |

At dække frem for at slette betyder også, at reglen fra 2026-11-14 om, at ingen af bogens tabeller må stå på personsletningens tilladelsesliste, **ikke ændres**. Det, der ændres, er
sætningen »UPDATE forbliver forbudt uden undtagelse«. Det er en ny undtagelse fra invariant 1; den står i `docs/decisions.md` og føjes til CLAUDE.md, når ændringen er i prod.

En UPDATE på bogens tabeller genkontrolleres næsten aldrig af andre triggere (de er `BEFORE INSERT` eller `AFTER INSERT`). Undtagelsen er identitetstilstanden, der skal passe med sin seneste hændelse. Værnet i afsnit 4 skal derfor kunne stå alene. Nogle få importtabeller har intet værn i dag;
dér er det dækningsfunktionen selv, der prøver hver række.

**En række er dækket, når teksten rummer `█`.** Tegnet findes ikke i bøgerne, og en import afviser det, undtagen når den gentager en dækket post uændret (afsnit 4).

## 3. Hvad der dækkes, og hvad der kun vises

**Grundreglen: dæk præcist, let bredt.** En dækning kan aldrig fortrydes; en linje på kontrollisten kan et menneske afgøre. De to opgaver har derfor hver sin regel og deler ikke søgning.

- **Dækningen** rører kun det, der er knyttet til personen med id, nøgle eller tegnposition, eller som redaktøren selv har valgt. At ord ligner, er aldrig nok.
- **Kontrollisten** laves bagefter med en bred navnesøgning i det, der er tilbage. Den ændrer intet, men den tier aldrig.

### 3a. Dækningen

»Personens kildepersonas« er dem, der er bundet til profilen, i alle lister. Står personen uden profil, er det den ene kildepersona, redaktøren peger på.

| Hvor personen står | Hvad der dækkes |
|---|---|
| **Personens egen post** | Hele posten, også det, der står om ægtefælle og forældre. Deres egne påstande og sidehenvisninger bliver |
| **En andens post** (som barn, ægtefælle eller forælder) | Hver klausul, der har personens omtale eller er bevis for en fortolkning, personen er part i. Resten af posten bliver |
| **En overskrift** | Kun når personens omtale er bundet til netop den overskrift. Ellers kontrollisten: et navn i en overskrift er oftest en stamfader eller en navnefælle |
| **En andens post, der har personens egen post inde i sig** (en ægtefælle i en liste; opgave 12d) | Netop det stykke, når posten ikke er rettet, og ordene er tegn for tegn ens. Ellers kontrollisten (`stykke_i_andens_post`) |
| **En andens post uden klausul om personen** | Omtalen selv, og posten kommer på kontrollisten |

- **Kun en gældende binding dækker andres tekst.** I en andens post tæller en fortolkning kun, når dens nyeste version ikke er afvist, og personen er part i den gældende udgave af parterne. Har redaktøren afvist forbindelsen, eller er parten rettet
  til en anden, handler klausulen sandsynligvis om en navnefælle, og en dækning kan ikke fortrydes. Klausulen er da altid en linje på kontrollisten (`rettet_uden_binding`), også uden navn. En afvist relation med personen som part dækkes heller ikke, men vises
  (`anden_oplysning`). Personens **egne** fortolkninger (`source_persona_id`) dækkes stadig i alle versioner. En omtale med rollen `primary` gør kun posten til personens egen, når den ligger på hele posten, ikke på en klausul.
- **Forekomsten er ikke altid posten.** Er forekomstens tekst (`source_record_occurrence`) præcis postens, dækkes den på de samme pladser. Er den ikke, er resten andres, og intet i den dækkes af sig selv. Den er da en linje på kontrollisten, når posten er berørt, også uden navn,
  og linjen har postens plads, hvis teksten står dér. En overskrift i en forekomst dækkes kun dér, hvor dens tekst står. De nuværende skrivere gemmer altid de to ens; reglen gælder, hvis en senere ikke gør.
- **Rettet post.** Klausulernes positioner gælder kun den udgave, klausulsættet hører til (`parent_text_id`). Har den gældende udgaves klausuler ingen binding til personen, dækkes intet i den gældende tekst; posten kommer på kontrollisten
  (`rettet_uden_binding`). At en klausul har samme ordlyd som en bundet i et ældre sæt, er ikke en binding.
- **Biografien** er bundet til sin post (`narrative_record_publication`). Er den tegn for tegn lig **den udgave, klausulsættet hører til**, dækkes de samme positioner. Ellers, eller uden binding, dækkes intet af sig selv;
  den er altid en linje på kontrollisten (`biografi_aendret`, `biografi_uden_binding`), også når intet navn står i den. Der ledes aldrig efter stykket med ordsammenligning: to søskende kan have samme linje, og den ene kan allerede være fjernet.
- **Hændelsen** (`haendelse`) dækkes, når dens biografi dækkes på position, dens spænd overlapper et dækket stykke, og teksten på spændet stadig er lig klausulen. Ellers kontrollisten (`haendelse_uden_position`).
- **Godkendelser og importhændelser** slås op på elementets nøgle (post, kildepersona, fortolkning eller observation), ikke ved at læse hele teksten igennem. Et element om to personer (`family_*`) hører til begge.
- **Påstande og kildehenvisninger** følger den fortolkning, de er skrevet fra (`interpretation_promotion`).
- **Ændringsloggen** følger rækken: en tidligere udgave, der er lig den udgave, positionerne gælder, dækkes på samme positioner. Andre tidligere udgaver samles i rækkens linje på kontrollisten (`aeldre_udgave`) og dækkes helt, hvis redaktøren vælger det.
  Loggen slås kun op på rækkens nøgle, aldrig ved at læse alle biografiers historik.
- **Andres noter og begrundelser** (»søster til …«) dækkes ikke af sig selv. De kommer på kontrollisten.
- **Flere udgaver af teksten.** Er en post rettet (`source_observation_text`), dækkes den gældende tekst efter reglerne ovenfor, og alle ældre udgaver og ældre klausulsæt helt.

### 3b. Kontrollisten

Den laves på databasen, som den ser ud **efter** dækningen, og dækker **alle mærkede kilder** og de offentlige rækker fra dem eller om den nærmeste familie, også når personen kun er bundet i én af listerne eller slet ingen.

- **Navnene** kommer både fra profilen og fra kildepersonaerne: fornavne, kaldenavn, fødenavn og slægtsnavn. Begge sider gøres ens først: samme tegnform, uden accenter, store bogstaver, bløde bindestreger og orddeling;
  »Karl-Johan«, »Karl Johan« og »Karljohan« er ens, og ejefald tæller med. Et navn på to bogstaver (»Bo«) søges som helt ord. »å« og »aa«, »ø«, »ö« og »oe« og »æ«, »ä« og »ae« er ens. Et fodnotetal sidst i et ord tæller ikke med.
  Et bogstav, der passer med et af personens fornavne, foran personens slægtsnavn (»Z. Malurthøj«) regnes som et fornavn og et slægtsnavn. Personens egne fornavne er aldrig slægtsnavne, heller ikke når de står i fødenavnet.
- **Det, søgningen ikke finder,** står fast på skærmen ved kontrollisten: stavefejl, kælenavne, navne skrevet sammen med et andet ord, og navne delt på andre måder end med bindestreg eller linjeskift. Flere skrivemåder føjes kun til, når de er set i en rigtig liste.
- **Hvad der vises:** i den nærmeste families poster, biografier og noter er ét navn nok. Andre steder kræves to af disse: et fornavn, et andet fornavn, et slægtsnavn, der **ikke** er listens eget, fødselsåret. Står kun ét fornavn, vises
  stederne som linjer, når der er højst fem i listen. Et sted, der i sig selv har nok til en linje, må aldrig ende i antallet, heller ikke når en ubundet kildeperson, en biografi eller en fortolkning overtager postens linje: den arver postens klasse. Er der flere, vises én linje `navn_for_almindeligt` med antallet, og skærmen siger, at de **ikke er set efter**. For den nærmeste familie erstatter et antal aldrig linjerne.
- **Hvor der søges:** postens tekst i **alle udgaver** (hele forekomsten, også uden for selve posten og uden en godkendt kobling), noter og begrundelser i mærkede kilder, også `decision_basis`, og de offentlige rækker, også den nærmeste families biografier uden kilde.
  Står navnet kun i en ældre udgave, er grunden `aeldre_udgave`, og posten får stadig kun én linje. Det gælder også tidligere udgaver af biografier fra de mærkede kilder i ændringsloggen. Kopierne i hændelser og godkendelser søges ikke for sig: de følger posten på nøgle.
- **Én linje pr. post eller biografi,** ikke pr. kopi. Linjen har id, sidetal, grund og positioner, aldrig navn eller tekst. Skærmen viser stedet med et opslag på id (afsnit 5), for redaktøren kan ikke vælge uden at se det.
- **Feltet er der altid,** når der findes en mærket kilde, også med en tom liste.
- **Et felt, der er dækket helt, er ikke på listen,** heller ikke når linjen ellers vises uden navn. Eneste undtagelse er et navn i en JSON-nøgle: nøgler dækkes aldrig, så linjen bliver, men uden et valg.
- **»Lad den stå« gemmes ikke,** for så stod der noget om en slettet. For personens egen kontrolliste er det skærmen, der kræver, at alle linjer er set. For det, en dækning ellers fjerner uset, kræver databasen svaret (`skal_besvares` nedenfor).
- **Kun mærkede kilder kan dækkes.** Hver linje har feltet `kan_daekkes`. Det er sandt, når alle rækkens kilder kan udledes og er mærket: kilden på rækken selv, en påstands henvisninger (også for dens ældre udgaver) eller den biografi, en hændelse er skåret ud af.
  Kan kilden ikke afgøres, eller er teksten også fra en umærket bog, vises linjen kun, og serveren afviser valget (`BOGTEKST_FUND_UKENDT`). En ældre udgave kan kun vælges, når alle kendte udgaver af rækken har en mærket kilde. Det, der **kun** er fra en umærket bog, er ikke på listen.
- **Det, der lades stå på grund af kilden, er aldrig tavst.** En påstand, der er udgivet fra en fortolkning om personen, dækkes af planen, når alle dens henvisninger er til mærkede bøger. Er den også fra en umærket bog, eller mangler en henvisning sin kilde,
  bliver den stående, og så er dens værdi, dato, rettelser og tidligere udgaver faste linjer, også uden navn. Citatet fra den mærkede bog i den samme påstand kan vælges. Det samme gælder en relation, der er udgivet fra en fortolkning om personen, en beskrivelse,
  der er skrevet efter personens egen post, og en biografi, der er bundet til en berørt post, men har fået en anden kilde. Det, personsletningen selv sletter, er ikke med.
- **Redaktørens og brugernes egne ord** (note, historie, forslag, overskriften på en ændring, en biografi eller oplysning uden kilde) vises, men dækkes ikke; de rettes, hvor de er skrevet. Overskriften på en ændring og en ældre udgave i loggen kan ikke rettes noget sted.

Grundene er en lukket liste, og hver har sine valg ud over at lade stedet stå:

| Grund | Valg, når `kan_daekkes` er sandt |
|---|---|
| `navn_staar_stadig`, `omtale_uden_klausul`, `rettet_uden_binding`, `ligner_ikke_bundet` | dæk stedet · dæk hele posten |
| `ubundet_person` (en kildepersona, der ligner; med dens id) | dæk teksten om den |
| `tidligere_koblet` (en kildepersona uden profil, som personen før har været koblet til; med dens id, også når navnet ikke ligner) | dæk teksten om den |
| `stykke_i_andens_post` (personens stykke i en andens post, men ikke helt ens, eller posten er rettet) | dæk stedet, når det er kendt · dæk et stykke, redaktøren markerer · dæk hele posten |
| `anden_laesning` (posten i en anden læsning af siden, hvor personens stykke ikke er fundet) | som `stykke_i_andens_post` |
| `bygger_paa_stykket` (en fortolkning om en anden, som bygger på en klausul, der rører det dækkede stykke, også når klausulen begynder før det: »Gift med …«. Kan pladserne ikke sammenlignes, fordi posten er rettet eller læst to gange, er alt det, der bygger på posten, med. Et navn i fortolkningens grundlag er sin egen linje, `anden_oplysning`) | dæk hele feltet |
| `anden_profil` (en kildepersona, der ligner, men som et tillægs identitetskort binder til en anden profil, der findes; uden den andens id og navn) | dæk stedet |
| `overskrift`, `overskrift_kopi` (linjenavn, kuld eller etiket med samme ordlyd som en dækket overskrift) | dæk hele feltet |
| `biografi_aendret`, `biografi_uden_binding`, `haendelse_uden_position`, `aeldre_udgave`, `andens_note`, `anden_oplysning` | dæk stedet · dæk hele feltet |
| `fri_tekst`, `navn_for_almindeligt`, `intet_navn`, `navn_ikke_soegt` | kun oplysning |

**Reglen: en linje forsvinder kun, når teksten er væk, eller nogen har svaret** (opgave 12u og 12y). For hver linje på listen før en dækning, både personens egen og forhåndsvisningens, gælder bagefter ét af tre:
den står på listen endnu, dens tekst er dækket eller ændret, eller redaktøren har svaret »lad den stå« i netop den dækning. Søgningen bygger på navne og fødselsår, som selv står i bogens tekst, så en dækning kan fjerne det,
der viste en helt anden linje. Reglen holdes derfor to steder, som kun deler den liste, redaktøren ser:

- **På forhånd.** Forhåndsvisningen giver i `skal_besvares` de linjer, der kan forsvinde, hver med en nøgle, og `red_slet_kildetekst` afviser med `BOGTEKST_MANGLER_SVAR`, til hver er dækket med eller besvaret. Rører dækningen noget,
  søgningen bygger på, kræver alle linjer svar. Dækkes kun noget af et stykke i en rettet post, kræver stykket svar, for resten af det har ingen plads bagefter. Det samme gælder en kildeperson, dækningen kun rører noget af. Kan det ikke afgøres, kræves svaret.
- **Bagefter.** I samme transaktion regnes listen igen, som den er nu, og hvert sted fra før prøves mod reglen. Er den brudt, rulles alt tilbage med `BOGTEKST_LINJE_TABT`. Nettet ser kun på listen, teksten på stedet og svarene, ikke på, hvorfor en linje
  skulle forsvinde. Det bruger kun id'er og summer, og kun til kaldet er færdigt. Et sted, der kun er på forhåndsvisningens liste, holder, når der intet er tilbage at dække i netop det felt, og en
  kildeperson, når der intet er tilbage i nogen af hendes rækker, også afviste, ældre versioner og grundlag. Er nettet i tvivl, afviser det.

Nøglen til et svar er en sum af linjen og af den tekst, stedet har nu, så et svar gælder ikke en tekst, der er ændret siden. Svaret gemmes ikke. En rettet post hos en anden bliver på listen, til hele posten er dækket; at navnet er dækket, er ikke nok.
`red_slet_person_helt` har intet valg, der kan fjerne en linje mellem visning og sletning: listen er regnet med søgeordene fra før dækningen, den er med i summen, og summen prøves, før noget skrives.

»Dæk stedet« gælder **én position** fra linjen, ikke alle træf i feltet: i broderens post kan samme navn også være hans eget mellemnavn. Vælges et sted i en post, regnes posten som berørt, så dens kopier i hændelser og godkendelser følger 3c.
Har forekomsten ikke en godkendt post, eller er stedet uden for posten, findes kopierne på forekomstens egen nøgle (importens element) og følger med, når de har forekomstens tekst eller en udgave af den.
En note i en kildepersonas identitet står også i identitetens seneste hændelse, og databasen kræver, at de er ens: vælges den ene, dækkes begge.

**Poster uden profil** (opgave 12d og 12u) er ikke linjer på listen, men et felt for sig, `poster_uden_profil`: antal pr. mærket bog og en sum af id'erne, aldrig navn eller tekst. Feltet er med i den sum, sletningen kræver,
så en ny post standser den; det gælder alle personer, også dem uden bogtekst. Skærmen henter posterne 2.000 ad gangen, når afsnittet åbnes, og kræver et kryds, som først kan sættes, når teksten i alle posterne er vist, før profilen kan slettes. En kildeperson med to hovedposter har en række for hver. Så er en post, databasen ikke længere ved, hvem er om, aldrig tavs.

### 3c. Stederne

**Stederne tages fra personsletningens eget inventar.** Hver række i `person_purge_inventar()` og `person_purge_undtagelser()`, der kan bære bogtekst, får én af tre handlinger: dækkes, slettes allerede, eller
bliver med en begrundelse. En test fejler, når en ny tekst- eller JSON-kolonne mangler en handling. Det omfatter mindst:

| Sted i databasen | Hvordan |
|---|---|
| `verbatim_text` i `source_record_occurrence`, `source_observation`, `source_observation_text`, `source_mention` | Samme tegnpositioner i alle fire; forekomsten kun, når den er præcis posten (3a) |
| `interpretation.value` og `decision_evidence` | Alle versioner af fortolkninger om personen, og relationer, personen er part i |
| `reimport_event.payload` | Hændelser for personens egen post og persona: alt undtagen nøglerne nedenfor. Hændelser for andres berørte poster: kun postens tekst (`verbatim_text` og `narrative.text`), og den helt |
| `reimport_authorization.authorized_elements` og `import_metadata` | Samme elementer efter samme regel |
| `evidence`, `context`, `basis`, `note`, `mapping`, `expected` i identitets-, anker-, revisions-, placerings-, promotions-, klausul-, kontrol- og genåbningsrækker, og `clause_flags` | Dækkes, når rækken hører til personens kildepersona, egen post eller en dækket fortolkning |
| `creation_import_disposition` (`noegle`, `vaerdi`), `creation_import_fortrydelse_raekke.raekke` | Dækkes efter samme regel; den sidste slettes i dag kun for en person med profil |

**I JSON er udgangspunktet, at alt dækkes.** Kun nøgler på en lukket liste bliver stående, og kun når værdien er et id, en version, en position eller et fast ord: det, senere læsere bruger
(`source_record_key`, `source_persona_id`, `interpretation_key`, `binding_id`, `event_id`, `predicate`, `rule`, `family_id`, id'erne i `result_receipt` m.fl.). `rule` og `family_id` afgør, hvad en fortrydelse sletter
(`import_fortryd_saet`). Tal uden for listen bliver `null`, for et årstal er også en oplysning. En ny nøgle er dermed dækket, til nogen har taget stilling til den. Listernes egne nøgler er
løbenumre (`<udgave>#<nr>`) uden navne.
I en kildepersonas identitet bliver programmets egne ord under `reason`, `basis`, `action` og `duplicate_binding`, så en anden, hvis note er dækket, stadig står i køen »opret person« og i dubletkøen. Er årstallene i `deceased` dækket med noten, skal
den anden afgøres igen, før personen kan oprettes: programmet sammenligner dem med klausulen.

**Kontrolsummerne i egne kolonner og fortolkningens nøgle bliver** (afsnit 7). De kan ikke læses som tekst, og en genberegning ville ramme skrivelisten, hændelserne og de nøgler, andre rækker peger på.
Summer inde i en dækket JSON-værdi dækkes med resten.

## 4. Værnene

- **Kun kilder, der er mærket.** En ny privat tabel, `private.bogtekst_sletbar(source_id, grund, oprettet_at)`, siger, hvilke bøger reglen gælder. Den skrives kun ved en ceremoni i prod: for en liste, når
  kilden oprettes; for en bog, vi har, ved en senere ceremoni. En række kan ikke ændres eller slettes. Tabellen klassificeres i `creation_import_tabelklasse()` og i personsletningens inventar. Den er valgt frem for et felt i skriverprofilen, fordi Bardenfleths gren ændrer profilens kontrol. Et tillæg kan ikke begynde, hvis kilden ikke er mærket (regel til B3).
- **Kun i netop den sletning.** Som ved personsletningen skrives en liste (transaktion, forbindelse, tabel, nøgle) før ændringen, og den tømmes, før funktionen er færdig.
- **Kun dækning.** `reject_evidence_mutation` og `reject_reimport_writer_mutation` slipper en `UPDATE` igennem, når rækken står på listen, kilden er mærket, og en funktion har efterprøvet, at den nye
  række er den gamle med tegn erstattet af `█` (i JSON: samme nøgler, og hver værdi er uændret, dækket eller `null`), og at kun de nævnte kolonner er ændret. Bogens ord kan altså dækkes, men aldrig
  omskrives. DELETE og TRUNCATE er uændrede.
- **Godkendelsen får et værn.** `reimport_authorization` rummer hele listens tekst i én række og har i dag ingen spærring mod ændring. Den får en trigger, der vogter de to
  kolonner med tekst: `authorized_elements` må kun dækkes, og `import_metadata` må udfyldes én gang, som importens egen udstedelse gør i dag, og derefter kun dækkes. Øvrige kolonner ændres som hidtil.
- **En dækket post tager kun imod sin egen dækkede tekst,** også når kun en del er dækket. En ny forekomst, observation, omtale eller klausul under posten, der ikke har de samme
  sorte felter, afvises med `BOGTEKST_DAEKKET`. En redaktør kan derfor stadig rette resten af posten. Dækkede overskrifter har en tilsvarende regel. Det gælder også en ny **godkendelse** med teksten, for den gemmer hele listen og kan kaldes for sig. En helt dækket klausul kan ikke være bevis for en ny fortolkning, men redaktøren kan stadig afgøre og rette ægtefællens og barnets gamle forslag. Værnet er nødvendigt: genåbnes en fortrudt import og
  køres igen med samme manifest, springer skriveren forekomsten over, men skriver observation og omtale på ny med den fulde tekst (`ensure_reimport_source_evidence`).
  Skal listen køres igen, laves et nyt manifest: personens egen post er ikke med, og andres delvist dækkede poster skrives med databasens dækkede tekst. Databasen giver kun tegnpositionerne, og dækningen lægges på det lokale udtræk, så ingen tekst hentes ud. Så beholder ægtefællen sin post som kilde.
- **Grænsen:** databasen kan genkende en dækket tekst, men ikke et navn, den ikke længere har. Nævner et nyt manifest personen i en oplysning om en anden, fanger databasen det ikke. Det bæres alene af det lokale værktøj, som fjerner personen, før manifestet laves, og efterprøver det færdige manifest. En redaktør kan også selv skrive navnet igen i en tekstrettelse.

## 5. Indgange

| Funktion | Ændring |
|---|---|
| `red_slet_person_helt_preview`, `red_slet_person_helt` | Forhåndsvisningen får en del om bogens tekst: antal dækkede poster pr. liste, kontrollisten og **hvad der bliver stående fra bøger, der ikke er mærket**. Dækningen sker i samme transaktion som sletningen |
| Ny: `red_slet_kildetekst_preview`, `red_slet_kildetekst` | Dækker det, redaktøren har valgt: en kildeperson uden profil, en hel post eller et fund på kontrollisten (én position eller hele feltet). Personens id kan gives med; det bruges kun til navnene og til at finde familien. Fundet prøves mod kontrollisten regnet **uden** valg eller med de valgte kildepersoner og hele poster; står det der ikke, afvises det. For `stykke_i_andens_post` og `anden_laesning` må redaktøren markere et vilkårligt stykke inden for feltet. Det, valget ellers fjerner uset, kræver et svar (`BOGTEKST_MANGLER_SVAR`), og er en linje alligevel væk bagefter, rulles alt tilbage (`BOGTEKST_LINJE_TABT`). Kun redaktion; en kildeperson, der er bundet til en profil, afvises |
| Ny: `red_slet_poster_uden_profil` | Posterne uden profil, 2.000 ad gangen: bog, side og id, aldrig navn eller tekst. Kun redaktion, og kun mod den sum, forhåndsvisningen gav. Skriver intet |
| Ny: `red_slet_kildetekst_uddrag` | Læser teksten omkring ét sted, så redaktøren kan se, hvad valget gælder. Kun redaktion, kun registrets kolonner. Rækker i `private` kun fra mærkede kilder; offentlige rækker og deres log, som redaktøren kan læse i forvejen, vises også, når de ikke kan dækkes (undtagen `paastand_korrektion` fra en umærket bog, som ingen klient kan læse, medmindre påstanden er udgivet fra en mærket), så hver linje på kontrollisten kan ses. Skriver intet |

- **Rækkefølgen for redaktøren:** se forhåndsvisningen, tag stilling til hver linje på kontrollisten, slet derefter profilen. Kontrollisten er med i den sum, sletningen kræver, så en ny linje standser den. Sletteboksen siger, at resten ikke kan findes igen bagefter, og ved det første valg, at en dækning ikke kan fortrydes, heller ikke hvis profilen alligevel ikke slettes. Hvert kald er helt eller intet; afbrydes redaktøren, regnes listen på ny.
- **Planen regnes én gang pr. kald,** under låsene, og gives videre til forhåndsvisning, kontrol og udførelse.
- **Låsene er dem, personsletningen allerede tager**, udvidet med de berørte lister og poster i samme orden. Andres poster er nye i låsemængden. Dertil kommer listens importrække, fordi dækningen lukker dens fortrydelse. Den tages tidligt og i samme orden som importprogrammet, så de to ikke kan låse hinanden.
- **Kendt rest: låsene dækker planen, ikke hele kontrollisten.** Låst er planens rækker, de poster og kildepersoner, der dækkes, og importerne i netop deres kilder. Kontrollisten søger i alle mærkede kilder og i familiens biografier, noter og oplysninger, og dem låser intet. Skriver en anden redaktør en note, eller kommer en post til i en anden liste, netop mens dækningen kører, kan linjen mangle i den ene forhåndsvisning; den er på den næste liste. Med én redaktør og ingen samtidig import kan det ikke ske.
- **Åben import.** Er listens import skrevet, men ikke udgivet, afvises sletningen med besked om at fortryde importen først. Efter udgivelsen lukker
  dækningen selv listens fortrydelse (`vindue_lukket_at` med grund). Det sker ikke af sig selv: i dag lukker den, fordi en række er væk, og ved dækning er alle rækker der stadig.
- **En fortrudt import** lader i dag teksten stå. Den kan derfor også slettes gennem funktionen for personer uden profil. Om en fortrudt liste skal kunne dækkes samlet, er udeladt, til der er et behov.
- **Medierne og siden i appen** er uændrede. Redaktionens skærm viser `█` i køen over kildepersoner; en pænere tekst er en senere webopgave.

## 6. Når den næste liste kommer

En slettet nulevende står også i de andre præsenslister. Uden en regel kommer både profilen og **teksten** ind igen, for posten skrives som kilde, uanset om personen oprettes.

- **Spørgsmålet stilles, før noget skrives.** Er en ny person i listen barn af, forælder til eller gift med en kendt person, og er der en dækket tekst om en i samme rolle i en liste, vi har, bliver det altid
  et kort: »Her er tidligere slettet en tekst. Skal personen med?« Basis til arket slår det op ad to veje: kildepersona → omtale → dækket observation, og de parter, der står på relationen til den kendte person.
  Begge veje består efter sletningen, selv om kildepersonaen er afvist (`not_a_person`).
- **Svaret »nej«** holder personens egen post helt ude af importen og erstatter teksten om personen i andres poster med `[udeladt]`, som bopæl allerede erstattes med `[bopæl udeladt]`. Teksten når aldrig databasen. Svaret står kun i arket, med postens nummer, og skrives ikke i databasen.
- **Er der ingen kendt familie i listen,** standser N3 (ingen løse personer). Det kort får samme svarmulighed.
- **Grænse:** reglen husker, at noget *er* slettet, ikke hvem. Redaktøren kan derfor svare forkert, hvis der er flere søskende. Arket viser listens navn, og det er redaktøren, der ved, hvem der bad om sletningen.
- **Fravalgt:** en liste over slettede personer. Projektejeren fravalgte 2026-11-14, at der står noget tilbage om en slettet.

## 7. Det, der bliver tilbage

| Hvor | Hvad | Hvad der gøres |
|---|---|---|
| **Stamtavler** | Bogens tekst om personen, efter beslutningen 2026-11-14 | Åbent, se afsnit 9. Forhåndsvisningen siger det tydeligt |
| Databasens sikkerhedskopier | Den gamle tekst | Ældes ud (højst 90 dage for egne kopier). Står i vejledningen |
| Databasens egne filer | Den gamle række, til PostgreSQL har ryddet op | Vejledningen kører `VACUUM` på de berørte tabeller |
| Projektejerens computer | `work_praesensliste_*`, arket og basis til næste liste | Et lille lokalt værktøj viser, hvilke filer der bærer spor. Projektejeren sletter listens mappe, når importen er færdig; bogen kan læses igen uden personen |
| Det private kilderepo på GitHub | En kopi af `work_praesensliste_*`, og alle tidligere udgaver i git's historik | Sporværktøjet køres også dér. Filerne slettes, **og historikken renses**; at slette den nyeste udgave er ikke nok. Projektejeren gør det selv |
| Den trykte bog og PDF'en | Alt | Uden for vores rækkevidde |
| Databasen | **Kontrolsummer** af de slettede rækker (`after_sha256`, `physical_fingerprint`, `structural_fingerprint`, `interpretation_key`). Teksten kan ikke læses ud af dem, men de kan bruges til at bekræfte et gæt | Bevidst rest. Fingeraftryk og `after_sha256` ligger kun i `private`. `interpretation_key` sendes også med til redaktionens kort, så en redaktør kan i princippet bekræfte et gæt på en enkelt værdi |
| Databasen | At en post er dækket, dens længde og sidetal, og at kildepersonaen er afvist | Kan kun ses af redaktionen |

## 8. Bevis

Alt med opdigtede personer i en syntetisk testbase:

1. **Ingen steder.** En liste med særlige, opdigtede ord importeres. Én person slettes. En søgning, der læser **alle** tekst- og JSON-kolonner i `public` og `private` fra kataloget, finder ingen af ordene, når redaktøren har dækket alle linjer på kontrollisten.
   Søgningen kender ikke afsnit 3, så et glemt sted gør den rød. Den køres også på personer uden profil. Prøvelisten skal igennem tekstrettelse, genåbning, rettet ægteskabsnummer, kontrolkørsel og
   importfortrydelse, for søgningen fanger kun de steder, der er skrevet i.
2. **De andre.** Alle andre rækker er ens før og efter, bortset fra dækkede tegn, og der er dækket præcis de tegn, planen nævner. Ægtefællens, barnets og forælderens profil og kilder vises som før for gæst, medlem og redaktør.
3. **Værnet.** Databasen afviser, også på godkendelsen, at ændre ét bogstav til et andet, at dække uden for en sletning, at dække en post i en bog, der ikke er mærket, og at slette rækken.
4. **Genkørsel.** Import, fortrydelse, dækning, genåbning og samme manifest igen: afvises, og søgningen i 1 finder stadig intet. Søgningen gælder også, når kun godkendelsen er forsøgt. Med et nyt manifest efter reglen i afsnit 4 går importen igennem, ægtefællen har sin
   kilde, og søgningen finder intet.
5. **Læserne.** Hver funktion, der læser `payload`, `authorized_elements` eller `verbatim_text` efter afsluttet import, køres på en dækket post, svarer uden fejl og giver **samme svar for de andre personer** som før.
   Det gælder især læsere, der tæller vielser i teksten eller tager alle fortolkninger, der ikke er afvist. Listen laves fra kataloget.
6. **Samtidighed.** Sletning mod udgivelse af et tillæg, mod en tekstrettelse og mod en anden sletning i samme post. Ingen baglås.
7. **Næste liste.** Den slettede person giver et kort. Efter svaret »nej« er personen ikke oprettet, og søgningen i 1 finder intet fra den nye liste.
8. **Tid.** Under 5 sekunders CPU som redaktør, både på en liste med 500 poster og for en person med egen post i seks lister, med en ændringslog i prods størrelse. Tallet er i alt, med resten af personsletningen. Redaktørens grænse er 8 sekunder.
9. **7b uændret.** 7b's tests og testvektorer er ens, og `person_purge_tilladte_tabeller()` er uændret.

10. **Reviewets eksempler.** Hvert af reviewets fund fra 2026-12-26 er en fast test, der var rød på den første udgave. Dertil: »Bo« dækker ikke »Boede« eller »Nibo«, en fremmed med ordret samme sætning er uændret, og en søskende med samme fødselslinje er uændret, også når redaktøren selv har fjernet personens.
11. **Aldrig stille.** For hvert sted, hvor søgningen i 1 stadig finder et af personens ord efter en sletning **uden** valg, skal kontrollisten før sletningen have haft en linje. Et antal (`navn_for_almindeligt`) gælder kun uden for den nærmeste familie. Prøvens søgning deler ikke kode med kontrollisten.
12. **Andet review (2026-12-26).** Hvert fund er en fast test: skrivemåderne ovenfor, en egen post i en anden liste, når fornavnet står mange steder, en afvist og en rettet forbindelse, et navn kun i en ældre udgave. I bevis 11 må et antal kun forklare et sted med ét fornavn og hverken
   fødselsår, andet fornavn eller andet slægtsnavn.
13. **Forekomst og post.** Med en andens sætning foran posten, med en rettet post, med en helt anden tekst og med en overskrift: forekomsten er uændret uden valg, linjen har de rigtige pladser, og kun det valgte sted dækkes.
14. **Kopierne følger et valgt sted**, også uden en godkendt kobling og uden for posten. En kopi med en anden tekst eller en anden nøgle er uændret.
15. **Kun mærkede kilder.** For hver tabel, der kan vælges, både som den står og i ændringsloggen: det samme valg dækker, når rækkens kilde er mærket, og intet, når den ikke er.
16. **Alt på listen kan ses.** Uddraget viser teksten på hver linje med en nøgle, også dem, der ikke kan dækkes, og på linjens steder. Værnet prøves begge veje: en række i `private` fra en umærket bog, en kolonne uden for registret og en fremmed tabel afvises.
17. **Kilden gør intet tavst.** Påstande, citater, rettelser, relationer, beskrivelser, biografier og deres tidligere udgaver uden et eneste navn, med både en mærket og en umærket kilde, kun en umærket og en ukendt: hver har sin linje, og kun det mærkede citat kan vælges.
    Er alle kilder mærkede, er alt dækket, og der er ingen linje. Et felt, der er dækket helt, er ikke på listen med et valg, prøvet på hver grund.
18. **Dækningen bryder ingen regel.** Ellers skrev PostgreSQL rækken med bogens ord i fejlen og i serverloggen. Hver CHECK på en kolonne, der kan dækkes, prøves med tekst, tal, tomme og sammensatte JSON-værdier: holder den før, holder den efter.
    Hver kolonne i hver række fra de mærkede kilder dækkes i ét kald med alle triggere, NOT NULL og unikke nøgler, også hændelser med lige lange nøgler. De tre unikke nøgler med en kolonne, der kan dækkes, står i testen, så en ny kræver en ny prøve.

Ændringen i prod kræver sit eget ja, efter en prøve på en lokal kopi.

## 9. Spørgsmål til projektejeren

| Spørgsmål | Anbefaling |
|---|---|
| **Skal det også gælde nulevende i stamtavlerne?** Stamtavlen 2018-20 har egne poster om 46 nulevende (`docs/database-historik.md`, 149b). I den lokale prøve mod den stamtavle var alle personer i Reventlows lister kendt i forvejen. Slettes en af de 46, bliver stamtavlens tekst stående, selv om listens er væk | **Ja, for personer, der er nulevende, når de slettes.** Ellers indfrier B ikke det, det blev valgt for. Prisen: løsningen er den samme, men stamtavlens tekst ligger også i biografier og kildehenvisninger, posterne nævner flere andre, og prøverne skal dække de ældre skrivere. Det er et særskilt trin efter listerne og forsinker dem ikke |
| **Må de andre i en post miste bogens ord om sig selv?** Slettes Anna, dækkes hele hendes post. Den kan også rumme bogens linje om hendes mand. Hans profil, oplysninger og sidetal bliver, men ordlyden kan ikke læses mere | **Ja.** Linjen om ham siger næsten altid også noget om Anna, fx vielsen |
