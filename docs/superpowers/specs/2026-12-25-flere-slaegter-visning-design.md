# Vis flere slægter på web og mobil (7b L4, trin S13)

**Status:** gennemgået (GO med rettelser, indarbejdet 2026-12-25); bygges efter [planen](../plans/2026-12-25-flere-slaegter-visning.md). Inventaret er læst i koden på `origin/main`
(`6984993a3`); prod er ikke målt, og ingen tests er kørt.

| Adgangskrav (roadmap) | Svar |
|---|---|
| Roadmapmål | Trin 7b: import af von Walstorp, von Muggele og Revenfeld |
| Led i værdikæden | Visning for læseren (L4, trin S13 i [7b-spec'en](2026-12-01-7b-samlet-importvej-design.md) §6.3) |
| Leverancetype | Generel: næste slægt (Bardenfleth, Ahlefeldt) skal ikke kræve ny kode |
| Værdi | Læseren ser fire slægter i stedet for én slægt med fremmede linjer; redaktøren kan gennemse før udgivelse |
| Færdigbevis | L4's: »appen i prod viser hver slægt for sig og er prøvet mod en kopi i tre tilstande«. Testene i afsnit 7 bruger opdigtede data; prøven mod en kopi laves i 7b-sessionen |
| Erstatter | Den faste slægtsliste i `nav.ts` og `slaegter.ts` samt »slægt nr. 1« i Redaktionen |
| Review-budget | Én runde på spec'en (Opus) og én pr. PR |

## Kort fortalt

Projektejeren: »Slægterne ser ud til at blive oprettet som linjer under slægten reventlow i stedet for egne slægter.«

Databasen er rigtig: hver slægt har sin egen række, og hver linje peger på sin slægt. Fejlen er i visningen. Web og mobil har
en liste i koden med kun Reventlow og viser alle linjer, de får, under den. Læsere ser det ikke i dag, fordi personerne er
skjult. Projektejeren ser det, fordi en redaktør også får skjulte personer. Udgives slægterne nu, ser alle det.

Løsningen: slægterne læses fra databasen, og hver side viser kun sin egen slægts linjer og personer. Der skal **ingen
databaseændring** til og **ingen ekstra kald før første visning** på de nuværende sider.

**Rettelse til opgaven: læsere skal se `active` og `historical`, ikke kun `active`.** Udgivelsen sætter de tre slægter til
`historical` (uddød), ikke `active` (`schema.sql:36593`; 7b-spec'en S0). En regel om »kun active« ville holde dem skjult, også
efter udgivelsen. Skjul sætter dem tilbage til `inactive`.

## 1. Hvor koden antager én slægt

»Forkert efter udgivelse« er det, en læser ville se, hvis slægterne blev udgivet uden ændringer.

### Web, læserflade

| Sted | Kode | Forkert efter udgivelse |
|---|---|---|
| Slægtslisten | `web/src/data/nav.ts:47-50`, `:118` | De nye slægter mangler i menuen; deres adresser siger »Slægten findes ikke« |
| Menu, titel, faner | `web/src/Folgesvend.tsx:69`, `:711`, `:940`, `:1009`, `:1024-1025` | Kun Reventlow; præsensfanen (kun redaktør) ville stå under alle slægter |
| Forsiden | `web/src/components/HomeView.tsx:62`, `:88`, `:99` | Reventlow får alle slægters personer og linjer med i tallene |
| Slægtens forside | `web/src/components/AboutView.tsx:81`, `:109`; `web/src/Folgesvend.tsx:1068` | De nye linjer og personer regnes med til Reventlow |
| »Om slægten« | `packages/core/src/omSlaegten.ts:38`; `web/src/data/public.ts:639-650` | Den første slægtstekst i svaret vises, uanset hvis den er. Får en ny slægt en indledning, kan den stå på Reventlows side |
| Redaktionens forslag | `web/src/data/home.ts` (`redaktionensForslag`) | Fastgjorte personer fra andre slægter vises på Reventlows forside |
| Slægtsnavn på personer | `web/src/data/bygModel.ts:103`; `packages/core/src/slaegtsrod.ts:39-42`; `packages/core/src/statuslinje.ts:46-51`; `web/src/components/personVisning.tsx:23` | Alle, der er født i en slægt, får navnet »Reventlow« i linjen under navnet, når de ikke har et eget adelsnavn |
| Personsiden | `web/src/components/PersonSide.tsx:143-148`, `:187`; `web/src/components/DetailPanel.tsx:40` | En Walstorp får etiketten »Reventlow«, Reventlows våben på slægtskortet og et link til Reventlows stamtræ |
| Våben ved personer i feedet | `web/src/components/feed/PersonVaaben.tsx:10-13` | Reventlows våben ved personer fra de andre slægter |
| Våbensiden | `packages/core/src/vaabenOversigt.ts:32-61`; `web/src/data/public.ts:179-197` | Bogens våbengalleri og ukoblede våben ville stå under enhver slægt |
| Besiddelser | `web/src/Folgesvend.tsx:1062`; `web/src/data/public.ts:116-143` | Alle godser under enhver slægt |
| Kort | `web/src/components/OverviewMapView.tsx:35`; `web/src/components/KortFiltre.tsx:54`, `:113` | »Hele slægten« betyder hele registret; alle linjer i samme liste |
| Stamtræets start og »Skift« | `packages/core/src/stamtraeFokus.ts:50-68`; `web/src/components/StartFra.tsx:32-42`; `web/src/Folgesvend.tsx:428` | Alle stamfædre blandes. Nøglerne sorteres som tekst, så slægt nr. 10 kommer før nr. 1 og kan blive startperson for Reventlow |
| Linjefilter i stamtræet | `web/src/components/TreeSearch.tsx:64`; `web/src/Folgesvend.tsx:627` | Alle slægters linjer under »Hele slægten« |
| Søgning | `web/src/components/SoegView.tsx:103`, `:105` | Teksten nævner kun Reventlow; linjerne står i én bunke uden slægt |
| Personvælger, bogmærker | `web/src/components/PersonVaelger.tsx:74`; `web/src/data/bookmarks.ts:182-204` | Kun linjenavn, så man ikke kan se hvilken slægt |
| »Er vi i familie?« | `packages/core/src/slaegtskab.ts:14-19`, `:199-216` | Beregningen virker på tværs. Teksten taler om, »hvordan linjerne hænger sammen«, selv om det er to slægter |
| Præsenslisten | `web/src/components/PresensView.tsx:367`, `:373`; `web/src/data/presensLinjer.ts:84`; `web/src/components/primitives.tsx:22` | Fast tekst »Reventlow«; skal kun findes for slægter med en præsensliste |
| Revenfelds S404 | `packages/core/src/linjeVisning.ts:31`; `web/src/components/PersonSide.tsx:147` | »S404« og en »linje« med slægtens eget navn vises, selv om linjen kun er teknisk |

### Forsidens færdige fil og startfilen

| Sted | Kode | Betydning |
|---|---|---|
| Forsidens fil | `web/api/forside-data.ts`; `web/src/data/forside/klient.ts:7` | Filen antager ingen slægt. Den er bygget som gæst og kan være forældet i op til godt et døgn |
| Filen lige efter udgivelse | `web/src/data/forside/udpak.ts` | Mangler de nye personer i filen, udelades »ikke nævnt«-grundlaget. Intet forkert, men tynde kort, indtil filen er ny |
| Filen lige efter skjul | samme | Navne og tekstuddrag kan ligge i den offentlige fil, til den er fornyet. Om noget kan nå skærmen, er **ikke efterprøvet** |
| Feedet | `packages/feed/src` | Ingen fast slægt, men på en slægts forside bygges det af alle personer |
| Tidlige kald | `web/src/data/tidligeKald.ts` | Kaldene er låst ordret til appens af `tidligeKald.test.ts` og skal ændres sammen med dem |

### Redaktion (web)

| Sted | Kode | Problem for redaktøren |
|---|---|---|
| Overskrift | `web/src/Redaktion.tsx:2399` | Fast »Reventlow« |
| Linjefilter ved personer | `web/src/Redaktion.tsx:1505`, `:2607` | Alle linjer uden slægt |
| Entiteten »Slægten« | `web/src/Redaktion.tsx:1434`, `:2651`; `web/src/data/redaktionRead.ts:352`, `:754-771` | »Generelt« er altid slægt nr. 1, så de andre slægter kan ikke få en indledning. De nye slægters rodrækker har ingen kode og bliver til »Linje null« |
| Våbenejere | `web/src/data/redaktionRead.ts:1638-1650`; `web/src/components/VaabenEjere.tsx:19-26` | Henter kun `active`. En udgivet slægt (`historical`) kan **aldrig** få et våben |
| Sammenligning af udgaver | `packages/core/src/matchUdgaver.ts:447-476`; `web/src/components/SammenlignUdgaver.tsx:289`, `:318` | De nye slægter står kun i 2018-20. Deres personer bliver til opgaver uden modstykke i 1939 og til forkerte forslag |
| Kildehenvisninger i sammenligningen | `web/src/components/MatchOversigt.tsx:39-41`, `:98`; `web/src/components/KandidatSammenligning.tsx:51-53` | Kode uden slægt; S404 vises råt |
| Kvalitetsark | `web/src/components/PersonKvalitetsark.tsx:111-113`, `:383`, `:466` | Filter på rå kode; samme kode kan dække linjer i to slægter |

### Mobil

| Sted | Kode | Forkert efter udgivelse |
|---|---|---|
| Slægtslisten | `mobile/src/data/slaegter.ts:1-20`; `mobile/src/components/SlaegtArk.tsx:49-52`; `mobile/src/app/(tabs)/index.tsx:32`, `:383` | Kun Reventlow, med alle personer talt med |
| Slægtens sider | `mobile/src/app/(tabs)/(slaegter)/slaegt/[slug]/` (`_layout.tsx:15`, `index.tsx:30-50`, `om.tsx:16`, `praesens.tsx:369`, samt besiddelser, våben og stamtræ); `mobile/src/data/selectors.ts:16-22` | Som web: fælles tal, fast navn, ingen opdeling |
| Person og feed | `mobile/src/app/person/[id].tsx:550`; `mobile/src/components/feed/PersonVaaben.tsx:13`; `mobile/src/data/personUdgave.ts:71` | Reventlows navn og våben på alle |
| Stamtræ, søgning, kort | `mobile/src/components/TraeSkaerm.tsx:87`, `:184`; `mobile/src/app/(tabs)/soeg.tsx:70`, `:326`; `mobile/src/components/KortSkaerm.tsx:426-443`; `mobile/src/data/hjem.ts:19`; `mobile/src/data/gaaTilForslag.ts:18`; `mobile/src/store/useStore.ts:272`, `:1185` | Alle linjer blandet |
| Redaktion | `mobile/src/app/redaktion/entitet/slaegt.tsx:24`; `mobile/src/data/redaktionRead.ts:411`, `:702-719`; `mobile/src/data/presensLinjer.ts:113` | »Generelt« er altid slægt nr. 1 |
| Kopien på telefonen | `mobile/src/data/lokalKopi/format.ts:13` | Skjulte personer kan ses uden net, til kopien er fornyet (højst 30 dage) |

Gamle omdirigeringer (`about.tsx`, `arms.tsx`, `estates.tsx`, `kort.tsx`, `praesens.tsx`) peger på Reventlow. Det er rigtigt og skal blive.

## 2. Løsningen

### 2.1 SKAL være på plads før udgivelse

**A. Slægterne læses fra databasen.** Kaldet til tabellen `slaegt` findes allerede (sammen med våbnene). Det udvides med navn,
sorteringsnavn og status og bliver fælles for hele appen.

- Læsere ser `active` og `historical`. Alt andet, også en fremtidig ukendt status, er skjult.
- Redaktører ser også `inactive`, mærket **»Ikke udgivet«**. Indtil rollen er kendt, behandles man som læser. En almindelig
  indlogget bruger er læser.
- Rækkefølgen er alfabetisk efter `sorteringsnavn`. Navnet vises, som det står i databasen.
- En slægt kaldes aldrig »uddød« ud fra status `historical`: Reventlow og de andre vises ens.
- Reventlow bliver liggende i koden som startværdi, så siden kan tegnes, før listen er hentet. Fejler hentningen, vises
  Reventlow alene, og menuen siger, at de øvrige slægter ikke kunne hentes. En tom liste eller en liste uden Reventlow er også en fejl.
- Listen hentes forfra ved login, logout og brugerskift, som våbnene. Den huskes ikke i browseren. »Senest besøgt« vises kun, når
  slægten er synlig for den aktuelle bruger, og målingen af sidevisninger sender aldrig en skjult slægts navn.
- Præsenslisten vises kun for slægter, der har et præsensskema i `lineage_scheme`. Rettighederne til den er uændrede.

**B. Hver person hører til sin egen slægt.** Slægten findes gennem personens linje (`lineage.slaegt_id`), ikke ved at antage
Reventlow. Det styrer navn, etiket, våben og link til stamtræet. Hører en person til flere slægter, vises alle i etiketten
(besluttet i webredesignet); våbnet på slægtskortet vises kun, når der er præcis én.
»Vis i stamtræet« går til den første i alfabetisk orden. Skjulte slægters linjer tæller heller ikke med her, når man er læser.
Personsiden tager slægtens navn fra det kald, den allerede laver; link og våben følger, når slægtslisten er hentet.

**C. Personer uden linje (ægtefæller og deres slægtninge).**

- De får aldrig slægtens navn eller våben. Sådan er det også i dag. *Undtagelse fra 26/12:* den, en udgave regner til slægten uden nummer og
  linje, hører til slægten og får begge dele ([decisions](../../decisions.md) 2026-12-26).
- På en slægts sider tæller de med, hvis de gennem ægteskab eller forældre/børn når et medlem af slægten uden at gå gennem en
  anden slægts medlem. En ægtefælle kan derfor høre til to slægters sider.
- Det samme gælder en person med linje i én slægt, der er gift ind i en anden: han vises i stamtræet dér, men står ikke på listen og tælles ikke med (rettet 26/12), og beholder sin egen
  slægts navn, etiket og våben. Søgningen gennem familien går ikke videre fra ham.
- »Vis i stamtræet« bruger den slægt, personen vises under. Er der flere eller ingen, vises træet uden slægtsbjælke.
- Kan en person ikke kobles til nogen slægt, findes han gennem søgning og direkte link, men står ikke på en slægts side.

**D. Hver slægts sider viser kun slægtens egne data:** tal, linjer, »Om slægten«, forslag, feed, stamtræets start og »Skift«,
våben, besiddelser og kort. En besiddelse hører til ejernes egne slægter (rettet 26/12: ikke til slægter, hvor ejeren kun står som nær familie) og kan stå under flere. Våben og
besiddelser, der ikke er koblet til nogen, bliver under Reventlow, hvor de står i dag. Stamtræ og »Er vi i familie?« følger
fortsat familien på tværs af slægter.

**E. Søgning og den fælles forside går på tværs,** men viser slægten: linjefiltre er grupperet pr. slægt, og søgeresultater,
personvælger og bogmærker nævner slægten, når der er mere end én synlig.

**F. Den tekniske linje vises ikke.** Reglen læser data, ikke navnet Revenfeld: har en slægt præcis én linje, og hedder linjen
det samme som slægten (navn eller `canonical_label`), skjules linjeniveauet. Der tælles rækker i `lineage` med kode, ikke linjer med
synlige personer. På personsiden, hvor kun personens kreds er hentet, afgør navnet det alene. Så er der ingen linjechip, »1 linje« eller »S404«; kildehenvisningen er »nr. N«
og udgaven. Muggeles linje VIII har sit eget navn og vises.

- Personerne er stadig *født i slægten*, og linjens stamfader er stadig stamtræets start. Reglen må derfor **ikke** lægges i
  `erTekniskLinje` (`packages/core/src/lineage.ts:21`), for så ville Revenfelderne miste slægtsnavnet. Den bliver et særskilt
  mærke på linjen, som listerne filtrerer på.
- Kendt rest: får slægten en ældre udgave med egen linjerække, er der to rækker, og reglen slår fra.
- Får en senere slægt én rigtig linje med slægtens eget navn, skjules den også. Det koster ikke læseren noget, da navnet er det samme.

**G. Redaktionen kan skelne slægterne.** Linjevælgere grupperes pr. slægt, også med »Ikke udgivet«. »Generelt« forbliver
Reventlows (se 2.2), og rodrækker uden kode vises ikke. Våbenejere kan vælges i alle slægter uanset status. Kvalitetsarket får slægt på linjen og i
filteret. I sammenligningen holdes en person udenfor, når hans slægt ikke har en stamtavle i den anden udgave.

**H. Neutrale tekster, når noget mangler.** Siden påstår i dag, at *bogen* ikke nævner noget. Det kan den ikke vide:
projektejeren har fundet to tilfælde, hvor bogen gør, og importen ikke fik det med. Teksterne siger derfor kun, hvad der er
registreret. Ordlyden findes allerede i mobilens stamtræ (`mobile/src/components/TraeSkaerm.tsx:895`).

| I dag | Ny tekst | Hvor |
|---|---|---|
| Ikke angivet i Aarbogen. | Ikke registreret endnu. | `web/src/components/PersonSide.tsx:307` |
| Ingen børn angivet i Aarbogen. / i bogen | Ingen børn registreret endnu. | `PersonSide.tsx:357`; `web/src/components/FokusTrae.tsx:180`; `mobile/src/app/person/[id].tsx:401` |
| Ægteskab ikke angivet | Ægteskab ikke registreret | `PersonSide.tsx:332`; `FokusTrae.tsx:189`; `mobile/src/app/person/[id].tsx:385`; `mobile/src/components/TraeSkaerm.tsx:447` |
| Intet ægteskab / Ingen søskende angivet i bogen | Intet ægteskab / Ingen søskende registreret endnu | `FokusTrae.tsx:172`, `:157` |
| Bogen angiver ikke, hvilket ægteskab børnene stammer fra. | Det er ikke registreret, hvilket ægteskab børnene stammer fra. | `packages/core/src/fokusTrae.ts:43` (web og mobil) |
| Mor/Far/Forældre ikke angivet i bogen; Den anden forælder er ikke angivet i bogen | Mor/Far/Forældre ikke registreret; Den anden forælder er ikke registreret | `packages/core/src/fokusTrae.ts:86`, `:88` |
| Periode ikke angivet | Periode ikke registreret | `packages/core/src/ejerraekke.ts:14` |
| Aarbogen nævner ingen ejere af … | Der er ikke registreret ejere af … | `web/src/components/EstatesView.tsx:152`; `mobile/src/app/besiddelse/[id].tsx:129` |
| Aarbogen viser ingen fælles ane med dig | Ingen fælles ane med dig er registreret | `web/src/components/SlaegtskabsLinje.tsx:34`; `mobile/src/data/slaegtskabsLinje.ts:30` |
| Aarbogen viser ingen forbindelse / ingen fælles ane for … | Ingen forbindelse registreret / Der er ikke registreret en fælles ane for … | `packages/core/src/slaegtskab.ts:199-216` |
| … som bogen angiver dem; ægteskab tæller ikke | … som de er registreret; ægteskab tæller ikke | `packages/core/src/slaegtskab.ts:216` |
| Aarbogen viser ikke, hvordan linjerne hænger sammen | Det er ikke registreret, hvordan linjerne hænger sammen (»slægterne«, når de er fra hver sin) | `packages/core/src/slaegtskab.ts:210` |
| Ingen blodsforbindelse i Aarbogen | Ingen blodsforbindelse registreret | `mobile/src/data/ditStamtrae.ts:21`, `:76` |
| Aarbogen har ingen kortlagte steder for … / Ingen steder fra Aarbogen inden for 50 km | Ingen kortlagte steder registreret for … / Ingen registrerede steder inden for 50 km | `mobile/src/components/KortSkaerm.tsx:334`, `:395` |
| Aarbogen har endnu ingen indledning til slægten. | Der er endnu ikke lagt en indledning ind for slægten. | `web/src/components/AboutView.tsx:132` |
| Intet portræt i Aarbogen. | Intet portræt registreret endnu. | `web/src/components/PersonSide.tsx:471` |

Teksten om ejernes rækkefølge (`EstatesView.tsx:157`, mobil `besiddelse/[id].tsx:134`) ændres fra »slægtens medlemmer, som Aarbogen
nævner som ejere« til »de personer, der er registreret som ejere«. »Findes ikke i Aarbogen« og »hedder … i Aarbogen« (`web/src/Folgesvend.tsx:1086`,
`web/src/components/SlaegterMenu.tsx:100`, `EstatesView.tsx:47`, `mobile/src/app/besiddelse/[id].tsx:64`,
`mobile/src/components/kort/KortSoegeresultater.tsx:42`) bliver til »findes ikke her« og »Ingen slægt/Intet her hedder …«. En skjult slægt
står jo i bogen. **Uændret:** »Forældrene kendes ikke ifølge bogen« (`fokusTrae.ts:88`),
for den bygger på en registreret oplysning fra bogen, og Redaktionens tekster om bogens egne ord.

### 2.2 Kan vente

- **Indledninger til de nye slægter (åben rest).** De udgives uden. Udgiv og skjul rører ikke indledninger, så der findes ingen vej, der
  holder en indledning privat, til slægten er udgivet. Redaktionen får derfor ikke en ny vej til at skrive en, før det er løst. »Om slægten«
  viser kun slægtens egne tekster.
- **Godser uden synlig ejer.** Importen har oprettet 0 godser, så de tre slægter er uden problem. Krav, før en import opretter godser: et gods, hvis
  ejere alle er skjulte, må ikke vises for læsere.
- **Personer, der allerede fandtes,** og som også står i en ny slægts bog uden at være knyttet til den i databasen: de vises gennem familien, men
  uden den nye slægts etiket.
- Slægt på de **8 personposter uden nummer** i bogen (se afsnit 5).
- Knytte ukoblede våben og galleriet til den rigtige slægt i Redaktionen.
- Mobilens fulde slægtsliste med bogstavregister (fase 4 i mobilnavigationen, venter på #622) og slægtsfilter på kortet (#652).
- En egen, delt fil pr. slægt til feedet og hentning af kun én slægts data (#622).
- Hændelser og billeder for de nye slægter (7b S12).

## 3. Koden er live, men slægterne er skjult

**For læsere er alt uændret** bortset fra teksterne i H. Skjulte slægters personer sendes ikke til læsere, og linjelisten bygges af de
personer, man har fået. Det sikres på to måder:

- Er der kun én synlig slægt, opdeles **personer, besiddelser og feed ikke**. Så kan en person uden kobling ikke forsvinde fra dagens
  sider ved en fejl.
- **Linjer og slægtsnavne** filtreres derimod altid på synlige slægter, også hvis en skjult linje skulle komme med i et svar.

Slægternes *navne* kan allerede i dag læses direkte fra databasens åbne adresse (besluttet, B62); appen viser dem ikke for læsere.
Når den anden slægt udgives, kan Reventlows tal falde lidt, fordi personer uden kobling ikke længere tælles med. Forskellen måles i PR 1
på opdigtede data og aflæses af redaktøren i gennemsynet.

**Rækkefølge:**

1. PR'erne merges, og web går live. Kontrollér som gæst, at intet er ændret.
2. Projektejeren gennemser som redaktør (afsnit 4).
3. Udgivelse (importens aktivering). Kræver projektejerens særskilte ja. Mobilen er ikke en forudsætning, men projektejeren får at vide, at
   telefonappen viser slægterne som linjer under Reventlow, til den er bygget igen.
4. Udgiv web igen med det samme, så forsidens gamle fil ryger. Kontrollér som gæst.
5. **Eventuelt skjul:** kør importens »skjul igen«, og udgiv web igen med det samme. Slægterne forsvinder af sig selv ved næste
   indlæsning, og gamle links siger »Slægten findes ikke her«. Åbne faner og telefonens kopi følger med, når de henter igen.

Koden skal ikke rulles tilbage ved skjul. Omvendt må web ikke rulles tilbage til før PR 1, mens slægterne er udgivet.

## 4. Gennemsyn før udgivelse

Projektejeren logger ind som redaktør på den almindelige hjemmeside. De tre slægter står i menuen med »Ikke udgivet«, og samme
mærke står øverst på deres sider og på personsiderne. Alt andet ser ud som for en læser.

Tjekliste pr. slægt: antal personer og linjer · stamtræets start · en person født i slægten, en ægtefælle og en person uden nummer ·
våben · besiddelser · søgning · at Reventlows sider ser ud som før.

- Kladder til personernes tekster vises allerede for redaktører på personsiden, når personen er skjult (`web/src/data/public.ts:412-442`).
  At det også gælder de importerede tekster, bekræftes i gennemsynet.
- »Om slægten« er tom for de nye slægter (se 2.2).
- Feedet på en skjult slægts side er tyndt, fordi forsidens fil er bygget som gæst.
- Bagefter kontrolleres i et privat vindue uden login, at slægterne **ikke** kan ses.

Skal det ses før merge, kan grenen lægges på `preview/<navn>`.

## 5. Database

**Ingen databaseændring før udgivelse.** Slægter, linjer og skemaer kan allerede læses af web og mobil. Importens fortryd og skjul
berøres derfor ikke.

**Løst 26/12** med blokken `slaegtsmedlem-uden-linje` ([decisions](../../decisions.md) 2026-12-26). Sådan stod det før:

**Kendt begrænsning:** 8 af de nye personposter står uden nummer i bogen. De er knyttet til slægten i databasen, men ikke til en linje, og
klienterne må ikke læse den tilknytning. De vises på slægtens sider gennem deres familie, men deres egen side mangler slægtens navn og våben.
Det er ufuldstændigt, ikke forkert. Det kan senere løses med en lille læsefunktion, der kun giver person og slægt for personer, man
må se. Den rører ingen tabel eller trigger og forstyrrer hverken fortryd eller skjul, men er en prod-ændring med egen godkendelse. Jeg anbefaler at vente.

## 6. Hastighed

Målene i #622 og grænsen i `web/e2e/personside-kald.spec.ts` (højst 19 kald på en personside, ingen kald til hele tabeller) skal holde uændret.

| Side | Ændring i kald |
|---|---|
| Forside, slægtens forside, våben | 0: slægtskaldet flyttes fra våbenhentningen og deles med den. Siden venter ikke på det |
| Personside | 0 før siden er vist: Reventlow siges straks. En anden slægt nævnes først, når slægtslisten har bekræftet, at læseren må se den; indtil da går »Vis i stamtræet« til Reventlows træ. Har personen eller familien en linje, hentes listen, når siden er vist (det samme kald som våbnets). Ellers hentes den ikke. Målt: 19 kald, som før |
| Andre sider (stamtræ, besiddelser, kort, søgning, slægtskab) | Ét lille kald, sendt samtidig med sidens øvrige; siden venter ikke på det |
| Direkte link til en ny slægt | Venter på slægtslisten, før slægtens data hentes: ét kald først, og de tidlige kald, der gør de andre sider hurtige, bruges ikke dér. Slægtslisten sendes fra startfilens første linje. En opdigtet slægtsadresse koster ét lille kald (i dag intet), men henter fortsat ikke slægtens data (#462) |

Opdelingen pr. slægt beregnes én gang pr. indlæst model. Hele registret hentes stadig på én gang; 137 personer flytter ikke meget, men Ahlefeldt gør.
Grænsen for at hente mindre er allerede besluttet (over 4 sekunder eller cirka 5.000 personer, `docs/decisions.md`).

## 7. PR'er

| PR | Indhold | mobil:-linje | Filer (skøn inkl. tests) |
|---|---|---|---|
| **0. Neutrale tekster** | H på web, i kernen og på mobil | »følger med i denne PR« | 25-30 |
| **1. Fælles kerne og webbens læserflade** | A-F på web, inkl. »Ikke udgivet«-mærket, grupperede linjevælgere, slægt på søgeresultater og målingen | »følger i PR 3« | 30-35 |
| **2. Redaktion på web** | G | »følger i PR 3« | 12-15 |
| **3. Mobil** | A-G på mobil; nyt versionsnummer til telefonens kopi | »er denne PR« | 20-25 |

PR 1 er kun et tillæg i den fælles kerne: de felter, mobilen bruger i dag (fx `model.slaegtsnavn`), bliver stående til PR 3, så mobilens
typetjek og tests er grønne.

PR 2 og 3 bygger på PR 1 og kan laves samtidig. **Åbne PR'er:** #892 og #903 rører Redaktionen, og #892 også `public.ts` og telefonkopiens format.
De bør merges før PR 2 og 3, og versionsnummeret er »det næste ledige«.

**Tests.** Alle bruger opdigtede slægter og personer.

1. **Tre tilstande på web og mobil:** skjult + gæst (resultatet er præcis som uden de nye slægter), skjult + redaktør (vises med mærke),
   udgivet (`historical`) + gæst (vises uden mærke). Dertil almindelig indlogget bruger, »rolle ikke kendt endnu« og login/logout. Det
   skjulte tilfælde prøves med skjulte rækker i slægt, linje og skema og en synlig person med linje i en skjult slægt.
2. **Kernen:** flere slægter på samme person, ægtefælle mellem to slægter, person uden kobling, teknisk linje (skjult, men personerne har
   slægtsnavn og startperson), slægt nr. 10, samme linjekode i to slægter, og navne med »von«: personens eget adelsnavn vises, som det
   er registreret; uden et sådant vises slægtens navn fra databasen, uden tilføjet »von«.
3. **Skjul:** fra udgivet til skjult forsvinder slægten fra menu, forside, søgning og feed, også med en gammel forsidefil. Det lukker det,
   der ikke er efterprøvet i afsnit 1.
4. **Fejl:** slægtslisten kan ikke hentes, er tom eller har en ukendt status; tidlige kald på en ny slægts adresse; ukendt adresse henter ikke slægtens data.
5. **Tekster:** en test finder »angivet i bogen/Aarbogen« i læserfladen, så de ikke kommer igen. Tests, der kræver, at den gamle tekst
   *ikke* vises (fx `personside-kald.spec.ts`), rettes til den nye, ellers kontrollerer de intet.
6. **Redaktion:** en udgivet slægt kan få våben; en slægt uden 1939-stamtavle giver ingen opgaver i sammenligningen.
7. **Stamtrælink** for en ægtefælle uden linje og for en person i to slægter. Kaldtesten for personsiden udvides med en person med linje.
8. `tidligeKald.test.ts`, `personside-kald.spec.ts` og hele e2e-suiten lokalt før merge af PR 1 og 2.

Desuden en linje i `docs/decisions.md` om synlighedsreglen og den tekniske linje, og opdatering af `status.md` efter udgivelsen.

## 8. Afgjort

Udgivelsen venter ikke på telefonappen; projektejeren får følgen at vide, når der spørges om udgivelsen (afsnit 3). Desuden: alfabetisk
rækkefølge, navne som i databasen, fælles søgning på tværs, og at de 8 personposter uden nummer venter. Der er ingen åbne spørgsmål.
