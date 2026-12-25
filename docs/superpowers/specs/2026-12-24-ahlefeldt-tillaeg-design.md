# Ahlefeldt (DAA 1929) gennem importvejen: tillæg til specen for ældre udgaver

Status: rettet efter spec-review 24/12 (to blokerende og syv vigtige fund, alle afgjort her). Tillæg til [specen for Bardenfleth](2026-12-24-ny-udgave-bardenfleth-design.md); her står kun det, der er anderledes i 1929.
Beslutning: `docs/decisions.md` 2026-12-24. Målinger: [forundersøgelsen](../../evidensbaseret-genimport/ahlefeldt-forundersoegelse/README.md).
Bogtekst, navne og adresser på mulige nulevende står ikke her.

## 1. Kobling til roadmappen

| Spørgsmål | Svar |
|---|---|
| Roadmapmål | Forberedelse af næste slægt efter 7b og Bardenfleth. Det aktive mål (7b) er uændret |
| Led i værdikæden | Kilde og tekst → klausuler → udtræk → personer → familier → aktivering |
| Leverancetype | Udgavens egne data og profiler. Fælles kode får kun valgfri argumenter |
| Værdi | 1.380 poster fra en udgave, databasen ikke har |
| Færdigbevis | Afsnit 6 |
| Erstatter | Håndoprettelse i Redaktionen. Ingen eksisterende vej fjernes |

## 2. Bærende valg

1. **Kun én ny databaseregel ud over Bardenfleths D1-D9:** D10, titel midt i ægtefællens navn (decisions 2026-12-25). Den fjerner 71 håndoprettelser her og
   gælder alle ældre udgaver. Det øvrige, importen ikke kan udtrykke, rettes i Redaktionen ud fra en navngiven liste. En
   databaseregel til hver ville koste mere end arbejdet.
2. **Ingen post udelades stiltiende.** Alt, der ikke kommer med i selve importen, står i afsnit 4 med antal.
3. **Listerne afgøres af Claude** med bogens tekst som bevis. Projektejeren godkender dem samlet ved sha256 og får kun de reelle tvivl (afsnit 5).
4. **Fælles filer:** uden de nye argumenter er resultatet uændret, og Bardenfleths låste facitter er beviset. Intet merges, før Bardenfleths udtræk er
   kørt, fordi deres godkendte manifest binder filerne.
5. **Rettelser i Redaktionen venter, til fortrydelsesfristen på 14 dage er udløbet.** En rettelse lukker for at fortryde hele importen. Indtil da står de
   11 dubletter som to personer. Det er en bevidst afvigelse fra grundspecens »læseren må ikke se to personer« og kun for afdøde.

## 3. Ændringer i værktøjet

| # | Forhold i 1929 | Løsning | Status |
|---|---|---|---|
| V1 | S1, placering og positivliste deler op uden form og rettelser | Alle tre får `form` og `rettelser` og kalder samme hjælper | bygget |
| V2 | Linjer har romertal (I-XV) | Nøglen `AH-<linje>.<slægtled>.<flok>-<nr>`; et romertal er en linje, når formen er `fortloebende` | bygget |
| V3 | Linjen `I` var 1948's ældre slægtsfølge | Reglen gælder kun poster fra en indledningsfil | bygget |
| V4 | Overskrifter fandtes med de klassiske mønstre | De tages fra formens egen tolkning. En overskrift over to linjer bliver ét spænd (11 overskrifter, 32 børn) | bygget |
| V5 | Ingen overskrift `Stamtavle` | Slægtsteksten går til første linjeoverskrift | bygget |
| V6 | Positivlisten udelukker mulige nulevende og kræver svar om 255 andre | `alle_poster` med beslutningens dato i `model-leverandoerer.json`. Gælder kun, når listen er låst, og ingen er udelukket | bygget |
| V7 | Delte ord | `--saml-orddeling` med udgavens liste | findes |
| V8 | Forkortelser i 1929 | `klausulregler-daa-1929.json`: de klassiske plus 13 | bygget |
| V9 | Vielser, hvor teksttællingen ikke er udtrækkets | Se nedenfor | data |
| V10 | 33 af 321 børneflokke (171 børn) kan ikke få forælder af D6's læsning | Se nedenfor | bygget i plan C, opgave 7; erklæringerne mangler |
| V11 | Importkædens forberedelse kendte kun den klassiske form | `--flok-form` og `--flok-rettelser`; kildeprofilen binder begge, så en glemt fil stopper | bygget |
| V12 | Kæden brugte altid de klassiske klausulregler | Claude-profilen peger på udgavens regelfil. Prøvet: 1.381 af 1.381 klausulsæt er ens i udtræk og kæde | bygget |

**V9.** I 11 poster tæller reglen flere vielser end udtrækket; hver bliver et kort med svar på forhånd. I 14 poster tæller den færre, i alt ca. 18.
Dækningskontrollen kan ikke se dem, for den tæller kun det, reglen finder. De fanges i stedet ved, at antal vielser pr. post skal være ens i de to udtræk.

**V10.** 18 flokke har kun »Børn:« uden slægtled, 1 har tekst efter henvisningen, 1 er stavet »Slægteled«. De 13 sidste står rettet i
`rettelser-daa-1929-ahlefeldt.json` og er af to slags. Familieskriveren kræver et godkendt forældrepar med et tegnspænd i forælderens post, men læser
ikke henvisningen igen. Derfor er ingen databasekode nødvendig:

- »Børn:« uden slægtled læser importværktøjerne som en henvisning til hele flokken.
- **8 flokke har en henvisning, der er trykt forkert** (forkert slægtled eller flok, »Brøn«, »Børn.«), 41 børn. Børnene får et erklæret par med
  henvisningens eget tegnspænd som belæg og rettelsen som begrundelse. `ref` har ingen værdier, for bogens egne er forkerte.
- **3 flokke har en rigtig henvisning, men en anden henvisnings trykfejl peger også på dem**, 7 børn. De får erklærede par; ellers har de to forældre.
- **2 flokke har ingen henvisning** (VI.7.II og X.7.III, 10 børn). Forælderen følger kun af flokkenes rækkefølge. Importen må ikke anføre en klausul, der
  ikke siger noget om børn, så de 10 oprettes uden forældre og får dem i Redaktionen med konfidensen `sandsynlig`.
- Facit: 319 af 321 flokke har opdelingens forælder, og de 2 ovenfor er de eneste uden. Enhver anden flok uden forælder er et åbent kort.

## 4. Personer og familier

Tallene kommer fra opdelingen og det første udtræk. Dem, der hviler på udtrækket, er foreløbige og dannes igen af kædens egne grundlag efter det nye.

| Forhold | Antal | I importen | Bagefter |
|---|---|---|---|
| Ægtepar, hvor begge har en post | 43 | Ægtefællen peger på den andens post (`klynge`), når porten tilbyder den. Vielsen tages fra den post, der har børnene, ellers mandens; den anden vielse får `opret_ikke` | 10 kræver intet; ca. 33 forbindes som »samme person«, se nedenfor |
| Ægtefælle uden et navn, importen kan bruge | 31 | Vielsen får `uden_navn`; børnene får kun den ene forælder | Oprettes i Redaktionen fra listen. 7 har intet fornavn i bogen, og for dem ændres intet |
| Samme mand gift to gange med samme kvinde, i én post | 1 | Den første vielse bæres, den anden får `opret_ikke` | Den anden vielse tilføjes |
| Ægtefælle uden egen post, der står i to poster | 11 | To personer. En klynge kræver en hovedpost, og D8 finder personen gennem posten | 11 »samme person« |
| Stamfader med kort post i den ældre linje og fuld post i sin egen | 14 | D8: den korte peger på den fulde | Intet |
| Mulige nulevende slægtsmedlemmer med post | 59 | D2: oprettes levende og skjult | Intet |
| Muligt nulevende slægtsmedlem uden post | 1 | Kan ikke oprettes: bogen henviser til en flok, der ikke er trykt | Oprettes levende og skjult |
| Ægtefælle, der efter reglen kan leve | 1 | Projektejerens svar, afsnit 5 | |
| Dødskort | 390, foreløbigt | `afdoed`, med bogens bevis pr. person | Intet |
| Børn under en kursiv overskrift, der siger moderen | 237 under 69 overskrifter | D5. I en simulering får 234 en mor; 3 i én flok får kun faderen, fordi efternavnet er stavet anderledes | Moderen til 3 tilføjes |
| Børn uden kursiv overskrift, moderen nævnt i den fede titel | 22 i 10 flokke | Kun faderen. En regel på efternavn kan ikke skelne i 2 af flokkene | Moderen tilføjes |
| Børn, hvor bogen ikke siger hvilken hustru | 17 i 3 flokke | Kun faderen | Intet; det er bogens viden |
| Børn, hvor bogen ikke henviser til flokken (V10) | 10 i 2 flokke | Ingen forældre | Forældrene tilføjes som `sandsynlig` |
| Børn af en forælder uden brugbar vielse | 20 | Kun den ene forælder | Intet for 16; 4 ses efter |

**Dødskort for ægtefæller.** Værktøjets grænse er en vielse senest 1920 (mindst 14 år gammel, altså født senest 1906). Fem mænd er gift 1921-1924. De
regnes for døde, fordi en brudgom var mindst 18, og de derfor også er født senest 1906. Det er en ny regel, som projektejeren godkender med listen.

**Par, som kandidatgaten ikke finder.** `klynge` kan kun vælges, når gaten selv har stillet den anden post op som kandidat. I den lokale prøve gjorde den det
for 10 af de 43 par: posten bærer kun fornavnet, mens vielsen har det fulde navn. For de øvrige ca. 33 oprettes ægtefællen som `ny_person` i den post, der har
børnene, og `opret_ikke` i den anden. Så er familien hel med det samme, og de to rækker for ægtefællen forbindes som samme person bagefter. En regel, der
finder dem af sig selv, hører til roadmappets punkt om genkendelse på tværs af slægter.

**Tærsklen for en sikker klynge er 1** i 1929-rygradsprofilen (`rygrad.klynge.sikker`), som i de to opdigtede bøger. Slægten gentager få fornavne, så en
klynge må aldrig samles uden et svar. Profilerne skrives, når kilderækken findes, for de bærer kildens nummer.

En vielse uden dato, eller hvor de to poster giver forskellig dato, følger den bærende post; to kendte uenigheder i bogen (IV.3.-.3 og VIII.7.-.1)
noteres på listen.

**Dubletter mod databasen** findes først på prøvekopien, med kandidatgaten. 16 Reventlow-ægtefæller i bogen er ventede træf. Kun afdøde sammenlignes af
en model; for andre bruges gatens tal og nøgler.

## 5. Spørgsmål til projektejeren (blokerer ikke klargøringen)

1. Én ægtefælle blev gift i 1927 og har ingen kendt død. Personen ville være mindst 113 år i dag. Navnet står også i hovedpersonens tekst, som udgives
   ordret. Hovedpersonen er født 1895 og regnes for død på grund af alderen; bogen giver ingen død. Anbefaling: ægtefællen regnes for død, så både person
   og tekst kan vises. Alternativet er at holde hele hovedpersonens post ude af importen. Parret er også forældre til den mulige nulevende uden egen post
   (afsnit 4): udelades posten, har barnet ingen forældre at blive knyttet til. Oprettes barnet, er vielsen skjult for læserne i begge tilfælde.
2. III.9.I.4 og XII.8.-.6 er formentlig samme kvinde, men bogen giver hende to forældrepar. Anbefaling: begge oprettes, og forbindelsen venter på svaret.
3. Samlet godkendelse af listerne ved sha256, inklusive reglen for de fem mænd i afsnit 4.
4. DDL, profil og kilderække i prod, og importstart. Først efter 7b og Bardenfleth.

## 6. Rækkefølge og bevis

1. **V1-V6 og V8 på egen gren.** Bevis: Bardenfleths facitter og positivliste uændret, og alle 1.380 poster gennem S1, placering og positivliste.
2. **Lås alt, der indgår i svarenes nøgle:** tekst og klausuler pr. post, prompt, profil og svarskema. Et foreløbigt og et endeligt input bygges med to
   prøve-id'er, og `genbind_svar.py` køres tørt på dem, før noget sendes. Ændres opdelingen i klausuler senere, er svarene spildt, og kun ét nyt
   udtræk er forhåndsgodkendt.
3. **Positivlisten låses** med sha256 og antal: 1.380 poster og slægtsteksten tilladt, 0 udelukket.
4. **Udtræk med Claude,** ca. 3.500 kald (målt: 11 af 20 tilfældige poster går videre til den anden model). Prøven på 43 poster og slægtsteksten gav
   0 stop og 0 afviste oplysninger, og fødsel, død og vielser svarer til det første udtræk eller til bogens tekst. Resten køres, når Bardenfleths udtræk med
   samme prompt og modeller er færdigt uden fund, der kræver en ny prompt.
5. **Krydstjek** mod det første udtræk: hver uenighed om fødsel, død, antal vielser eller børn ses efter i bogens tekst. Dødskortene dannes igen af
   kædens grundlag; beviset er 0 åbne kort uden for listen.
6. **Syntetisk base** med opdigtede personer gennem hele kæden, inklusive fortryd: hver række i afsnit 4, en bærer, der er stamfader, en post i to par,
   en ægtefælle med `opret_ikke`, en henvisning uden slægtled og en med trykfejl.
7. **Prøvekopi af prod,** når 7b og Bardenfleth er inde: dubletter, gatens kandidater, tid og en anonym læsning. Kravet er 0 synlige rækker om levende
   og 0 navne på de 60 mulige nulevende (61 med ægtefællen i spørgsmål 1, hvis svaret er nej) i udgivne tekster, talt af et script, der kun viser antal og postnøgler.

**Størrelse:** importen er ca. 15 gange Bardenfleths og omtrent fordobler databasen. Prøvekopien skal vise, at hvert trin holder sig under prods grænse på
2 minutter, og at de anonyme opslag holder 3 sekunder. Kan aktiveringen ikke det i ét, deles importen efter linje; så skal par på tværs af linjer
bindes til en person, der allerede er i databasen (`kort_samme`), og det prøves særskilt.

## 7. Ikke-mål

- Ingen ændring af prod, synlighedsregler eller apps.
- Ingen rettelse af bogens fejl i importen. De rettes bagefter som redaktionelle konklusioner med bogens påstand bevaret.
- Ingen import af DAA 1982-84.
- Supplementet i »Tilføjelser og Rettelser« (PDF-side 886, én person) kommer ikke med i importen; det tilføjes i Redaktionen med sin egen side som kilde.
