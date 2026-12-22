# Mobilens kernefunktion (#820 PR C): design

Fund: R38-07, R38-08, R38-13, R38-17, R38-20 i `docs/reviews/38-helhedsreview-web-mobil-2026-12-22.md`. Kun `mobile/`; ingen data, ingen database.

**R38-07, finderen starter tomt.** Appen valgte selv to personer ved opstart og igen, når friske data landede. Nu vælger kun læseren (eller et link).
Læserens valg bevares ved genindlæsning og oversættes til den foldede person. Et link bestemmer begge felter, som på web: `?a=7` giver et tomt
andet felt. Linket anvendes én gang, så en genindlæsning ikke overskriver et valg, læseren har lavet siden. Uden link står det sidste valg.
`relAId`/`relBId` bliver stående i indlæsningen og den lokale kopi (dens format er låst af tests), men bruges ikke længere.

**R38-08, ét navn og to indgange.** »Er vi i familie?« i menuen, på startskærmen for Dit stamtræ og på personsidens knap (før »Slægtskab«).
Skifterens korte »I familie?« bliver, fordi pladsen er målt, men skærmlæseren får samme navn (før »Find familieforbindelse«). Ingen egen fane
(besluttet 5/12). Web's menupunkt hedder stadig »Slægtskab«; `Folgesvend`/hovedet hører ikke til denne PR.

**R38-13, usikre forældre.** Samme regel som web: konfidensordet efter navnet; er udgaverne uenige, står »ifølge DAA 1939« i stedet, og mærket
»Udgaverne er uenige om moderen« under rækken.

**R38-17, bogmærker.** En knap øverst til højre på personsiden og i hver række på listen. Uden login fører den til Min side, som på forsiden.
På listen forsvinder rækken straks, som på web.

**R38-20, mørk tilstand.** Appen har kun lyse farver, så `userInterfaceStyle` sættes til `light` (Expo 58: gælder begge platforme; Android kræver
`expo-system-ui`, som er installeret). Loginfelterne får desuden faste farver. Kræver et nyt telefonbyg.

**Prøves på telefon:** loginfelterne i mørk tilstand, og at knapperne kan rammes og læses op.
