# Kortets fejlgrænse og forsidens kort for skærmlæser (#820, PR B)

Fund: R38-01 og R38-05. Belæg: `docs/reviews/38-helhedsreview-web-mobil-2026-12-22.md`.

## Hvorfor

Et kort, der ikke kan starte, tager i dag hele personsiden med sig: navn, familie og biografi forsvinder. Og en blind læser af forsiden hører
kun »Åbn profil for« og et navn; citatet, historien og kilden læses aldrig op.

## Veje, der blev overvejet

- **Fejlgrænse inde i `lazyMaps.tsx` (valgt).** Alle fire steder med kort er dækket, uden at siderne ændres, og nye steder får den med.
- Fejlgrænse hos hver kalder: fire steder at huske, og to af filerne er optaget af #622.
- Prøve WebGL, før kortet hentes: fanger ikke en kodefil, der mangler efter en ny udgivelse.

## Løsning

**R38-01 (web).** `lazyMaps.tsx` pakker hvert kort i en grænse med en besked i kortets egen plads. Kan kortet ikke starte (ingen WebGL):
»Kortet kan ikke vises i denne browser.« Kan kortfilen ikke hentes: »Kortet kunne ikke hentes.« og knappen »Genindlæs siden«. Skifter kortets
data, prøves der igen, så én fejl ikke følger med til næste person. Den ydre fejlgrænse nulstilles ved Tilbage og Frem, så læseren kan forlade en
side, der fejler; fejlsiden har ingen egne links, så andre sideskift findes ikke dér.

Rapporten foreslog ét genforsøg ved manglende fil. Det er målt og fravalgt: Chrome 149 sender ingen ny anmodning efter en kodefil, der én gang er
fejlet (afbrudt, 404 eller forkert type), før siden genindlæses.

**R38-05 (begge).** Kortets link og knap mister den etiket, der erstattede indholdet. Forbogstaverne i cirklen skjules for skærmlæsere. Mobilen
får hjælpeteksten »Åbner profilen«.

Ikke med: kortets indhold for tastatur (R38-28), startudsnit (R38-19), mobilens kort (det ligger i en WebView og kan ikke vælte appen).

## Prøver

- Kort, der kaster ved start, og kortfil, der ikke kan hentes: resten af siden står.
- e2e: personside og kortside uden WebGL; personside med afbrudt kortfil, der virker efter genindlæsning.
- Linkets og knappens navn rummer navn, citat og kilde.
