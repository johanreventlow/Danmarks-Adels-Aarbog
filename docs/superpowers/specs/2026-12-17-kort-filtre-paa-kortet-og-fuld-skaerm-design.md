# Web-kort: filtre på kortet og fuld skærm

Status: udkast til projektejerens godkendelse 2026-12-17, rettet efter Opus-review samme dag. Bygges efter merge af
PR #720 (#627), i én egen PR. Hører under #652 (kortets spor 4, rest).

## Hvorfor

Slægtens kort på web (`/slaegt/<slug>/besiddelser?visning=kort`, `OverviewMapView`) har tre vælgere over kortet:
linje, lag (stedtyper) og periode. Projektejeren (17/12) vil have dem ind på selve kortet, foldet sammen bag knapper,
der folder ud, når man vælger, og skjules igen bagefter. Samtidig skal kortet kunne vises i fuld skærm, og dér skal
filtrene følge med. Det kan de kun, hvis de ligger inde i kortets ramme.

## Valgt løsning: én knap pr. vælger (projektejeren 17/12, valg A)

```
┌──────────────────────────────────────────────────────┐
│ [Hele slægten ▾] [1700–1750 ✕] [Lag · 4 af 5 ▾]    ± │
│ ┌ Slægtens Kort ┐                                  ⛶ │
│                       (kortet)                       │
│ Hult punkt = … · skygge = …                 målestok │
└──────────────────────────────────────────────────────┘
```

- **Tre knapper** øverst til venstre inde i kortet. Hver viser sit aktuelle valg, så filtreringen ses, mens
  vælgerne er foldet sammen. Navne og ✕ som mobilens `KortPiller`:
  - Linje: »Hele slægten« eller linjens navn (reserve »Linje X«), med ✕ når en linje er valgt (→ hele slægten).
  - Periode: »Periode« uden valg; »1700–1750« med valg, plus ✕, der fjerner perioden og sætter »Vis også dem uden
    årstal« til igen (som mobilen). Knappen vises ikke, når ingen punkter har årstal (`PeriodeVaelger` viser da
    intet).
  - Lag: »Lag« når alle 5 er valgt; »Lag · 4 af 5« ellers.
- **Et tryk** folder den ene vælger ud lige under knappen; højst én ting er åben ad gangen, **også i forhold til
  stedboksen**: åbnes en vælger, lukker stedboksen, og åbnes stedboksen, lukker vælgeren. Indholdet er de
  eksisterende vælgere uændret: linjeknapperne, `LagVaelger` og `PeriodeVaelger`. Web skifter stadig med det
  samme (mobilens periode-ark har en »Vælg«-knap; den forskel bevares).
- **Lukker:** linje lukker ved valg. Lag og periode lukker ved tryk på knappen igen, tryk på kortet eller Escape
  (uden for fuld skærm). **Et tryk på kortet, mens en vælger er åben, lukker kun vælgeren** og åbner ikke et sted
  eller en klynge. Fokus vender tilbage til knappen.
- **Udfoldningen ligger inde i kortets ramme** (ingen portal til `document.body`, ellers følger den ikke med i fuld
  skærm). Rammen har `overflow: hidden`, så udfoldningen har største bredde 320 px og største højde = rammens højde
  − 80 px og ruller lodret.
- **Smal ramme:** knapperne brydes over flere linjer og holder 52 px fri til højre til zoomknapperne.
- **Kartouchen** (`kortPynt.css`: `left:14px; top:14px`) sidder i dag præcis, hvor knapperne skal stå. Når kortet har
  filtre, står den fast nederst til venstre over forklaringen, og kompasrosen flytter op under zoom- og
  fuldskærmsknapperne (projektejeren 18/12: skiltet må ikke rykke, når knapperne brydes); er rammen smallere end
  560 px, skjules kartouchen.
- **Afvist B** (én samlet »Filtre«-knap): viser kun antallet af aktive filtre, ikke hvilke, og ligner ikke mobilen.

## Tomt kort

I dag fjernes kortet helt, når filtrene giver 0 steder. I fuld skærm ville det smide brugeren ud af fuld skærm, og
knapperne ville forsvinde. Derfor: **`GeoMap` bliver på siden med tomme data**, og »Ingen steder …« vises som tekst
inde på kortet. Filtrene står altid i rammen. (Mens data indlæses, vises `MapFallback` som i dag.)

## Fuld skærm

- MapLibres `FullscreenControl` (MapLibre 5.24) øverst til højre under zoomknapperne, med `container` = kortets ydre
  ramme, så filterknapperne, stedboksen, forklaringen og kartouchen følger med.
- **iPhone:** Safari tillader ikke rigtig fuld skærm for andet end video. MapLibre bruger da en CSS-udgave
  (`position: fixed` over hele siden). Den beholdes (valg b), så iPhone også får kortet over hele skærmen; man
  forlader den med knappen igen (Escape findes ikke på telefonen).
- **Escape i fuld skærm** bruger browseren selv til at forlade fuld skærm; den lukker ikke en åben vælger dér.
- I fuld skærm fjernes rammens runde hjørner og kant.
- Stedboksen lukker, når kortet skifter størrelse (fuld skærm til/fra, vindue), fordi den er placeret med faste
  pixeltal.
- Det store kort (`OverviewMapView`) og lysboksen (`MapLightbox`) får knappen; ikke minikortet (det åbner allerede
  lysboksen ved klik). Besiddelsernes listekort (`EstatesView`) er uændret.

## Design i koden

- `GeoMap` får to valgfri props: `filtre?: ReactNode` (lægges i rammen øverst til venstre; over kortet og
  forklaringen, under stedboksen) og `fuldSkaerm?: boolean`. `GeoMap` bliver ikke klog på filtrene; dem ejer siden.
  »Én ting åben« styres af `filtreAabne`/`onLukFiltre` på `GeoMap`: åbne filtre lukker stedboksen, og et kortklik
  med åbne filtre lukker kun filtrene. Da stedboksen kun åbner ved kortklik, kan den ikke åbne, mens filtrene er
  åbne (planen, efter Opus-review).
- Ny komponent `KortFiltre` (web) med de tre knapper og udfoldningen. `OverviewMapView` flytter sine vælgere ind i
  den. Tilstanden (linje, lag, periode, visUdenAar) bliver i `OverviewMapView`, som får `key` efter slægten, så
  filtrene nulstilles ved skift af slægt.
- Teksten over kortet (»N steder kortlagt …«) bliver over kortet; i fuld skærm ses den ikke.
- Filtrene kommer ikke i URL'en (som i dag; ingen crawlbare URL-rum).

## Hvad rammer prod

Kun web (Vercel efter merge). Ingen database, ingen nye kilder (CSP uændret: ikonet er en `data:`-adresse).
**mobil:** allerede sådan (`KortPiller` + ark); fuld skærm er ikke relevant, fordi kortet i appen fylder skærmen.
Kendte forskelle bevares: mobilens periode-ark har »Vælg«, web skifter med det samme.

## Forudsætning

Det midlertidige zoomtal fra #720 skal være fjernet, før #720 merges (det står øverst til højre, hvor
fuldskærmsknappen kommer).

## Verifikation

- Testopsætning: den fælles maplibre-mock (`web/src/test/setup.ts`) får `FullscreenControl`, der gemmer sin
  `container`; `OverviewMapView`-testens mock af `GeoMap` viser `filtre`.
- Web-test: knapperne viser aktuelt valg (»Lag · 4 af 5«, periode, linje); én åben ad gangen, også mod stedboksen;
  linjevalg lukker; ✕ på linje og periode (periode-✕ sætter »uden årstal« til); tryk på kortet med åben vælger åbner
  intet sted; periodeknap skjult uden årstal; tomt kort viser stadig kort og filtre; fuldskærmsknappen får rammen
  som container; filtre nulstilles ved skift af slægt.
- Øjemål på preview: computer og iPad (fuld skærm med filtre, Escape forlader fuld skærm, tomt kort i fuld skærm),
  iPhone (CSS-fuld skærm, knap ud igen), smal ramme 360 px (knapperne brydes, kartouchen skjules).
