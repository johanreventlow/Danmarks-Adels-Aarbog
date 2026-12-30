# Revision af web og af kortet på web og mobil: flere slægter, flere slags læsere

**Status:** designudkast fra brainstorm med projektejeren 28-29/12. **Ikke godkendt til bygning.** Afgjort er kun det, der står under
»Afgjort«; resten er forslag. Næste skridt er de åbne spørgsmål, derefter review og en plan pr. spor.

Læst i koden på `origin/main` (`fc7bad2ff`). Ingen tests er kørt, og antal personer og steder under de nye valg er ikke målt.

## Hvorfor

- Mobilen har fået en mere sammenhængende navigation end web (`2026-12-04-mobil-navigation-design.md`).
- Begge er bygget, mens der kun var Reventlow. Nu er der fem slægter, og flere er på vej.
- Kortet bliver uoverskueligt, når der kommer flere besiddelser og steder.
- Læseren kan være en forsker eller interesseret uden slægtskab med nogen i bogen.

## Afgjort (projektejeren 29/12)

- **Web og app har samme grundidé:** samme opbygning og samme ord, men forskellig form og vægt. En forskel må kun blive, hvis den kommer af
  situationen. Det afløser »bevidst forskellige« fra juli (`docs/decisions.md` 2026-12-29).
- Brugere uden forbindelse til slægterne skal tænkes med fra begyndelsen.
- Denne brainstorm er grundlag for revisionen af web og af kortet på web og mobil.

**Trukket tilbage 29/12:** valget af menupunkter på web (Slægter · Dit stamtræ · Er vi i familie? · Kort). Projektejeren bad om at tage menuen
og konceptet forfra. Det, afsnit A2, A3 og åbent spørgsmål 2 siger om menuen, gælder derfor ikke. Næste åbne valg er, om man vælger udsnittet
(hele Aarbogen, en slægt, en person) før visningen (personer, stamtræ, kort, besiddelser).

## Fælles grundlag

**Grundregel (mobilens, nu også web):** kun Slægter har en valgt slægt. Alt andet går på tværs og falder aldrig stille tilbage til
Reventlow. Hvad man ser, står altid på siden.

**Udgangspunkt (forslag):** alt bygger på to almindelige valg, *en person* og *de slægter, man følger*. »Det er mig« er blot én måde at
vælge personen på.

| Læser | Udgangspunkt | Stamtræ | Kort |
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
  CLAUDE.md). Kortets position bliver i `#hash` (#652). *Afviger fra #652, som holder filtre ude af adressen; skal afgøres.*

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

- Menuen som afgjort. Min side flytter til højre ved Log ind. »Slægtskab« skifter navn til »Er vi i familie?« og beholder `/slaegtskab`.
- `/slaegter` viser hele registret (samme adresse som mobilen).
- Forsiden viser højst seks slægter: fulgte først, derefter senest besøgte, og et link til alle. I dag viser den alle.
- Slægtsbjælken får Kort som eget punkt. I dag ligger det under Besiddelser.

### A3. Stamtræ

- Ny side `/dit-stamtrae`. Startpunkt: personen i adressen → sidste person i dette træ → »Det er mig«/»Det er min forfar« → spørgsmålet
  »Hvem vil du begynde med?«. Aldrig en stamfader, siden selv har valgt.
- »Det er min forfar« findes på mobilen og skal med på web.
- Slægtens stamtræ husker sit eget sted, starter hos slægtens stamfader og stopper ved indgiftede (#792). Betingelsen for #792, slægt
  nummer to i prod, er opfyldt.
- Mobilens startkæde falder i dag tilbage til `STANDARD_SLAEGT`s stamfader (`useStore.ts`, `startTraeer` og `clearLinje`). Det fjernes.

## Spor B: kortet på web og mobil

Øverst står altid, hvad man ser, fx »Viser: Mine aner ▾« eller »Viser: Reventlow og Walstorp ▾«.

| Valg | Hvem tæller med | Start, når |
|---|---|---|
| En persons aner | Forældre og videre op, på tværs af slægter, og det, de ejede | Man har valgt sig selv, sin forfar eller en person at undersøge |
| Aner og deres familier | Som ovenfor, plus anernes ægtefæller og børn | Aldrig af sig selv; ét tryk fra personens aner |
| En eller flere slægter | Slægternes personer og besiddelser (dagens `slaegtensGeo`); linje ved netop én | Man kommer fra en slægts side eller følger slægter uden at have valgt en person |
| Alle slægter | Alt | Intet er valgt, eller man trykker »Vis hvor jeg er« |

- **Alle slægter begynder roligt:** på afstand kun besiddelser i klynger. Fødsel, vielse, død og begravelse kommer frem ved zoom, eller når
  laget slås til.
- **Hvor jeg er** viser alle slægter; området er selv afgrænsningen.
- **Intet skjules i stilhed:** kortet skriver fx »12 andre steder i udsnittet« med et link til at vise dem.
- **Usikre slægtskaber** blandt aner skal kunne ses som usikre (invariant 7).
- **Periode og lag** virker oven på valget, som i dag.
- **Web får et kort på tværs** på `/kort-her`, som åbner på Danmark og ikke beder om placering af sig selv. Slægtens kort bliver på
  slægtens side.
- **Besiddelser uden en ejer med slægt** lægges i dag hos Reventlow (`besiddelsensSlaegter`). De skal i stedet stå under Alle slægter uden
  slægtsnavn. Reglen er fælles kode og ændrer også listerne.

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

## Åbne spørgsmål til projektejeren

1. Er en person og fulgte slægter nok som udgangspunkt for forskere, eller skal et sted eller en periode også kunne være det?
2. Skal menupunktet hedde »Stamtræ« på web, med overskriften »Dit stamtræ«, når man har valgt sig selv? Afgjort er foreløbig »Dit stamtræ«.
3. Skal »En persons aner« være kortets start, når en person er valgt?
4. Skal ægtefæller uden egen slægt tælle med, når søgningen afgrænses til en slægt?
5. Må kortets valg stå i adressen, så det kan deles?
