# Revision af web og af kortet på web og mobil: flere slægter, flere slags læsere

**Status 2/1-2027:** A1, A2, A3, B1 og B2 er bygget og på main. Kort og stamtræ er holdt op mod de godkendte prøver, og afvigelserne er rettet. Kortets valg står i adressen på web. »Det er min forfar« er på web. Aarbogens kolonner stopper ved indgiftede (#792).

Læst i koden på `origin/main` (`fc7bad2ff`). Ingen tests er kørt, og antal personer og steder under de nye valg er ikke målt.

## Hvorfor

- Mobilen har fået en mere sammenhængende navigation end web (`2026-12-04-mobil-navigation-design.md`).
- Begge er bygget, mens der kun var Reventlow. Nu er der seks slægter, og flere er på vej.
- Kortet bliver uoverskueligt, når der kommer flere besiddelser og steder.
- Læseren kan være en forsker eller interesseret uden slægtskab med nogen i bogen.

## Afgjort (projektejeren 29/12, 1/1 og 2/1)

- **Web og app har samme grundidé:** samme opbygning og samme ord, men forskellig form og vægt. En forskel må kun blive, hvis den kommer af
  situationen. Det afløser »bevidst forskellige« fra juli (`docs/decisions.md` 2026-12-29).
- Brugere uden forbindelse til slægterne skal tænkes med fra begyndelsen.
- Denne brainstorm er grundlag for revisionen af web og af kortet på web og mobil.

**Navigationens grundregel (1/1, `docs/decisions.md` 2027-01-01):** først emnet, så visningen.

- Menuen fører til en ting. På en slægt og en person står en række med visninger under menuen; hele Aarbogen har ingen række.
- Kort, Søg og »Er vi i familie?« er selvstændige indgange på tværs af slægter.
- Filtre (slægt, linje, periode, lag) kan altid ses og nulstilles og påvirker aldrig andre faner.
- Stamtræet spørger, når intet er valgt. Skift af slægt bevarer visningen.
- Personsiden forbliver én side: rækken springer til afsnittene, og kun Stamtræ og Kort åbner for sig. Det tomme vises ikke.
- Appens Hjem beholder strømmen.

**Trukket tilbage 29/12:** det første valg af menupunkter på web. Den endelige menu står nedenfor.

**Menuen (1/1, `docs/decisions.md` 2027-01-01):** Slægter · Stamtræ · Kort · Søg, i samme rækkefølge på web og i appen. En slægts række er
Oversigt · Personer · Stamtræ · Kort · Besiddelser · Våben (· Præsensliste). »Er vi i familie?« står øverst på forsiden og Hjem, inde i Stamtræ
og på hver personside, ikke i menuen. Web og app har de samme læsere; en gæst ser højst en forside og eksempler.

**Stamtræet på web (1/1, `docs/decisions.md` 2027-01-01):** ét stort træ med to afstande, Familie og Slægt. Se A3.

**Kortet på web og mobil (2/1, `docs/decisions.md` 2027-01-02):** ét kort med »Viser« (alle slægter, op til fire slægter eller en persons aner). Se spor B.

## Fælles grundlag

**Grundregel (mobilens, nu også web):** kun Slægter har en valgt slægt. Alt andet går på tværs og falder aldrig stille tilbage til
Reventlow. Hvad man ser, står altid på siden.

**Udgangspunkt (forslag):** alt bygger på to almindelige valg, *en person* og *de slægter, man følger*. »Det er mig« er blot én måde at
vælge personen på.

| Læser | Udgangspunkt | Stamtræ | Nærliggende kort |
|---|---|---|---|
| Står i Aarbogen | »Det er mig« | Mit træ | Mine aner |
| Efterkommer | »Det er min forfar« | Forfarens træ | Forfarens aner |
| Forsker eller interesseret | Slægter, man følger, eller en person, man undersøger | Personens træ | De fulgte slægter eller personens aner |
| Ny gæst | Intet valgt | Spørger, hvem man vil begynde med | Alle slægter, på afstand kun besiddelser |

- Ingen skal vælge en rolle. Man følger en slægt på dens side og vælger en person, når man får brug for det.
- »Følg« erstatter mobilens planlagte »Fastgør«. Valget gemmes i browseren eller på telefonen, ligesom »Det er mig«.
- At undersøge en person er midlertidigt og ændrer ikke »Det er mig«. »Din oldefar« o.l. vises kun, når man har valgt sig selv eller sin
  forfar.
- Person, slægter og periode kan stå i adressen, så et udsnit kan deles. Det er altid query-parametre, aldrig nye sti-led (robotter, jf.
  CLAUDE.md). Kortets position bliver i `#hash` (#652). *Afviger fra #652, som holder filtre ude af adressen; afgjort 2/1, se nedenfor.*

**De sidste tre spørgsmål (2/1, `docs/decisions.md` 2027-01-02):** ægtefæller uden egen slægt tæller med, når søgningen afgrænses til en slægt.
Kortets valg må stå i adressen, dog aldrig »Dine aner«. Et sted kan senere være en egen start; en periode er kun et filter.

## Spor A: web

### A1. Søgning (web og mobil, reglerne i `packages/core/src/soeg.ts`)

I dag kan man vælge linje, men ikke slægt. En slægt uden viste linjer (Revenfeld) kan slet ikke vælges, og slægter er ikke
blandt resultaterne.

- Vælg en eller flere slægter i et felt med søgning. Linjerne vises først, når netop én slægt er valgt.
- Slægter er en gruppe øverst i resultaterne, med våben og link.
- »Søg i [slægt]« på slægtens side åbner søgningen med slægten valgt. Feltet i toppen søger altid i alt.
- Forslag: de samme personer tæller med som på slægtens forside, også ægtefæller uden egen slægt.
- Personer med samme korte navn (»NN«) får en linje, der viser, hvor de hører til, fx »gift med …«.

### A2. Menu, `/slaegter` og forside

- Menuen som under »Afgjort«. »Slægtskab« skifter navn til »Er vi i familie?« og beholder `/slaegtskab`.
- `/slaegter` viser hele registret (samme adresse som mobilen).
- Forsiden viser højst seks slægter: fulgte først, derefter senest besøgte, og et link til alle. I dag viser den alle.
- Slægtens række som under »Afgjort«. Kort ligger i dag under Besiddelser.

### A3. Stamtræ

**Visningen (afgjort 1/1 og 2/1 ud fra tre prøver med opdigtede personer):**

- Familie viser bedsteforældre, forældre, søskende og børn. Slægt er samme træ på afstand og begynder med tre led op og to ned.
- Man trækker, zoomer og folder ud på kortene. Antal led op vælges, fra to til seks. Linjen kan følges op gennem fædrene eller mødrene.
- Ved fem og seks led samles de ældste i fire grene (farfars, farmors, morfars, mormors aner), tegnet som små træer af våben med slægternes navne og en
  diskret markering af fælles og formodede aner. Man åbner én gren ad gangen; de andre står som en række øverst. På telefon allerede fra tre led.
- Stregerne følger altid de rigtige forældre, uanset hvem der er i midten. Bygges det, skal en test sammenligne hver streg med data fra alle udgangspunkter.
- Tilbage genskaber det forrige billede, også zoom og placering. Når noget foldes ud, flytter træet sig kun så meget, at resultatet kan ses.
- Uden en valgt person vises »Hvem vil du begynde med?« med søgning, »Er de i familie?« og slægterne.
- Træet regnes kun ud fra det, læseren må se. En skjult person nævnes ikke, heller ikke i antal, rækkefølge eller ægteskabsnumre.
- »I familie?« tegner forbindelsen som en rød vej i træet, viser den led for led og forklarer den med ordene fra `relationship.ts`.
- En ane, der står flere steder, er mærket, og alle veje kan vises. En sikker vej går forud for en lige så kort, der er formodet. Usikre slægtskaber står i teksten og tegnes stiplet.
- Ægtefæller har egne kort, og børn hænger på det rigtige ægteskab. Store søskendeflokke viser de nærmeste. Flere ægteskaber og
  halvsøskende følger reglerne i `byggFokusRaekker`, som appen bruger.
- Generationernes navne og fødselsår står til venstre. Et panel viser personen, uden at man forlader træet.
- Våbnene står i farve i træet, også ved personer. Personer uden våben har intet.
- Slægtens egen side beholder kolonnerne under navnet »Aarbogen«.
- Valgene svæver i hjørnerne over træet: »Viser«, fremhæv slægt og søgefeltet øverst; Familie, Slægt, Aarbogen, antal led og »I familie?« nederst. Panelet viser forældre,
  ægteskaber og børn. »Gennemse hele slægten« ligger i »Viser«.
- Ikke prøvet: rigtige data og hastighed, portrætter, tastatur og skærmlæser, deling og
  print. Ingen læsere har prøvet det. Det er ikke talt, hvor ofte en ane står to steder i de rigtige data.

**Start og stop (forslag):**

- Ny side for stamtræet på tværs (adressen følger menuens ord; mobilen bruger `/dit-stamtrae`). Startpunkt: personen i adressen → sidste person i dette træ → »Det er mig«/»Det er min forfar« → spørgsmålet
  »Hvem vil du begynde med?«. Aldrig en stamfader, siden selv har valgt.
- »Det er min forfar« vælges på Min side på web og i Dit stamtræ i appen.
- Slægtens stamtræ husker sit eget sted, starter hos slægtens stamfader og stopper ved indgiftede (#792). Betingelsen for #792, slægt
  nummer to i prod, er opfyldt. *Bygget for kolonnerne (»Aarbogen«) på slægtens egen side, på web og i appen: den indgiftede vises, men ikke hendes forældre,
  og »Hendes slægt: …« åbner hendes egen slægts træ. Familie og Slægt går fortsat på tværs af slægter som i den godkendte prøve; det gør menuens stamtræ også.*
- Mobilens startkæde falder i dag tilbage til `STANDARD_SLAEGT`s stamfader (`useStore.ts`, `startTraeer` og `clearLinje`). Det fjernes.

## Spor B: kortet på web og mobil

På en slægt og en person viser kortet altid den slægt eller person. Kortet i menuen viser alle slægter fra begyndelsen, med filter for en
eller flere slægter og en genvej til ens egne aner. Filtrene kan altid ses. Tabellen viser, hvem der tæller med.

| Kortet viser | Hvem tæller med | Hvor |
|---|---|---|
| En persons aner | Forældre og videre op, på tværs af slægter, og det, de ejede | Personens kort; genvej fra det fælles kort |
| Aner og deres familier | Som ovenfor, plus anernes ægtefæller og børn | Et tryk fra personens aner, aldrig af sig selv |
| En eller flere slægter | Slægternes personer og besiddelser (dagens `slaegtensGeo`); linje ved netop én | Slægtens kort; filter på det fælles kort |
| Alle slægter | Alt | Det fælles kort og »Vis hvor jeg er« |

- **Alle slægter begynder roligt:** på afstand kun besiddelser i klynger. Fødsel, vielse, død og begravelse kommer frem ved zoom, eller når
  laget slås til.
- **Hvor jeg er** viser alle slægter; området er selv afgrænsningen.
- **Intet skjules i stilhed:** kortet skriver det, når det selv udelader noget, fx at kun godser vises. Det, læseren selv har valgt fra, nævnes ikke.
- **Usikre slægtskaber** blandt aner skal kunne ses som usikre (invariant 7).
- **Periode og lag** virker oven på valget, som i dag.
- **Web får et kort på tværs** på `/kort` (i dag et gammelt link til Reventlows kort, der får ny betydning; mobilens `/kort-her` afstemmes), som åbner på Danmark og ikke beder om placering af sig selv. Slægtens kort bliver på
  slægtens side.
- **Besiddelser uden en ejer med slægt** lægges i dag hos Reventlow (`besiddelsensSlaegter`). De skal i stedet stå under Alle slægter uden
  slægtsnavn. Reglen er fælles kode og ændrer også listerne.

**Godkendt 2/1** ud fra to klikbare prøver med opdigtede steder, op til 40 slægter og cirka 1.800 steder; den anden efter input fra Codex:

- **Tal pr. landsdel på afstand.** Trykker man på Fyn, bliver Fyn det valgte område: panelet tæller kun Fyn, til man vælger hele Danmark igen.
- **Et tal på kortet er altid antal steder.** Antal oplysninger står i panelet.
- **Mellemafstanden er rolig:** omkring 14 klynger (8 på telefon), få fremhævede godser og byernes navne at finde vej efter.
- **Godserne først** gælder kun Alle slægter på afstand. Perioden ændrer aldrig, hvilke slags oplysninger der vises.
- **Våbnene står på kortet,** når man har valgt slægter eller en persons aner, men ikke ved Alle slægter.
- **Flere slægter:** stederne, hvor de mødes, er løftet frem, og der står, hvad mødet består i (gift med hinanden, begge har ejet godset …).
- **Perioden er en tidslinje** med valg af århundrede og årstal. Steder uden årstal står nedtonet (som afgjort 2026-12-07).
- **Søgefeltet i »Viser«** finder steder, slægter og personer.
- **Et steds panel** begynder med læserens forbindelse til stedet: hvilke aner, hvad de gjorde, og vejen dertil led for led. Formodede led siges med ord.
- **Et gods** viser sin historie som en bjælke med ejerslægternes våben. Huller står som »Ingen ejer oplyst«; derefter kan alle ejere åbnes.
- **En persons kort** begynder med egne steder fra personens side og med anerne fra »Dine aner«.
- **Steder uden for Danmark** har deres egen linje (Holsten, Skåne …). Kortet åbner på Danmark.
- **Udseendet:** kortet fylder hele fladen. Valgene er piller øverst til venstre, tidslinjen ligger fast nederst, og panelet til højre siger, hvad kortet viser (et ark i bunden på telefon).
- **Tilbage** husker valg og udsnit. På telefon står alle valg på to linjer.

Ikke prøvet: rigtige data og grundkort, fysisk telefon, skærmlæser og deling. Ingen læsere har prøvet det.

Valget bygges i `packages/core`, så web og mobil bruger de samme regler. Mobilens skærm læser fortsat gennem `useKortData()`.

## Rækkefølge

Hvert trin er en selvstændig PR med »mobil:«-linje.

1. **A1** Søgning med slægt.
2. **B1** Kortets valg: slægter og Alle slægter, det rolige overblik og besiddelser uden slægt.
3. **A2** Menu, `/slaegter`, »Følg« og forside.
4. **A3** Stamtræ på web og stop ved indgiftede.
5. **B2** Kortets valg: en persons aner og deres familier, og kort på tværs på web.

B2 kommer efter A3, fordi det bruger det samme personvalg.

## Hænger sammen med

| Issue | Forhold |
|---|---|
| #652 | Slægtsfilteret bliver en del af spor B. Stedsiden `/sted/<id>` er fortsat sit eget arbejde |
| #733 | Kortets enkle valg (klynger, usikkerhed) afstemmes med det rolige overblik i B1 |
| #792 | Bliver en del af A3 |
| #628 | »Følg« og personvalg hører til på Min side |
| #622, punkt 1b | Søgning, stamtræ og kort henter hele basen. Revisionen løser det ikke, og valgene skal kunne flyttes til databasen senere. Mål igen før A3 og B2 |
| #552 | Redaktionens menu og søgning er et særskilt spor |

## Ikke med

Login og medlemskab, færdigbyggede sider, redaktionen og nye tabeller. Kræver et trin alligevel en databaseændring, får det sin egen spec.

