# Personvalg og slægtsbånd (#820, PR A)

Fund: R38-02 (+ lav 8), R38-03, R38-04, R38-09, R38-10. Belæg: `docs/reviews/38-helhedsreview-web-mobil-2026-12-22.md`.

## Hvorfor

»Er vi i familie?« er sidens kernefunktion. I dag kan nogle personer ikke vælges, en læser får at vide, at en nulevende forælder »ikke er
i Aarbogen«, og et »ca.« foran et dødsår får et bånd mellem mor og søn til at forsvinde.

## Mål

1. Alle personer, læseren må se, kan findes og vælges i begge apps' vælgere, også når mange hedder det samme.
2. Vælgerne og søgesiden forstår navnet, som man siger og skriver det: titel, mellemnavn udeladt, stavemåde, »f. 1751«, »1751-1801«.
3. Et tomt svar påstår ikke, at personen mangler i Aarbogen.
4. Kun sikre årstal kan fjerne et bånd mellem forælder og barn.

Ikke med: databasen, om båndet 270-718 er rigtigt (redaktionen), kortets periodefilter, søgefeltet i stamtræet og redaktionens lister
(`buildBrowse`/`searchPool` leder stadig efter ét stykke tekst), »dobbelt brødre« (R38-11) og datoer på sammenlagte personer (lav 9).

## Veje, der blev overvejet

- **Én fælles søgning i kernen (valgt).** Vælgerne bruger samme match og årstalslæsning som søgesiden. Løser fire fund ét sted.
- Rette hver vælger for sig. Mindre ændring pr. fil, men de tre regelsæt bliver ved med at skride fra hinanden.
- Sende læseren videre til søgesiden ved mange træf. Kræver ingen ny liste, men afbryder valget af to personer.

## Løsning

### Søgning (`packages/core/src/soeg.ts`)

- `delAarstal` læser også »f.«, »født«, »d.«, »død«, »*« og »†« foran et årstal, spænd med streg (»1751-1801«, »1751–1801«) og parenteser om
  årstal. Mærket før årstallet smides væk: »f. 1751« betyder som i dag »født eller død 1751«; leveårene i listen viser hvilket. »d. y.« og »d. æ.« er
  en del af navnet og røres ikke, fordi mærket kun læses lige foran et årstal.
- Titler: først prøves søgeordet, som det er skrevet. Rammer det ikke personen, prøves det uden titler (greve, grev, grevinde, lensgreve, baron,
  komtesse, friherre, hr., fru, frøken m.fl. og »von«, »af«, »til«, »de«), og træffet rangeres efter de ordrette. Består søgeordet kun af titler,
  sker der intet nyt. Gælder kun personer, ikke godser (»Grevskabet …« er godsets navn).
- `personTraef(model, q)` er den fælles liste til vælgerne: rang, navn, fødeår (ukendt sidst), id.

### Webbens vælger (`PersonVaelger.tsx`)

- `personForslag` flytter til `soeg.ts` og giver `{ forslag, iAlt }`. Loftet hæves fra 8 til 50; listen kan rulles, og piletasterne ruller med. Det er
  nødvendigt, fordi en person uden årstal ellers stadig ikke kan nås. Største gruppe med samme navn er omkring 22.
- Under listen, uden for rullefeltet: »22 personer. Tilføj et årstal for at finde den rigtige.«, når der er flere end otte; over 50:
  »Viser 50 af 312 personer. …«.
- Intet fundet: `ingenTitel` (»Ingen hedder …«) og »Nulevende personer vises ikke offentligt. Begynd med en afdød forælder, bedste- eller
  oldeforælder.« Teksten er sand for alle roller og vises derfor uden at kende rollen.
- Linket til en person, der ikke kan vises, siger »kan ikke vises« i stedet for »findes ikke i Aarbogen«.
- `TreeSearch.tsx` får `LEVENDE_SKJULT_TEKST` ved nul træf.

### Mobilens vælger (`personValg.ts`, `PersonPicker.tsx`)

- `usePersonValg` bruger `personTraef`. Tomt felt giver som i dag alle i alfabetisk orden.
- Ny tekst ved nul træf: samme overskrift, »Prøv kun fornavnet, eller tilføj et årstal.« og nulevende-teksten.

### Sortering (`collation.ts`)

Mellemrum og bindestreg kommer før bogstaverne: Anna Holck før Annabel, Johan før Johanne.

### Slægtsbånd (`buildModel.ts`)

En ny ren funktion `sikreGraenser(tekst, spaend)` i `aarSpaend.ts` giver de grænser, årstallet kan bevise. `aarSpaend` og kortets
periodefilter er uændrede, så `aarSpaend.test.ts` står.

| Bogens ord foran årstallet | Tidligst | Senest |
|---|---|---|
| intet | året | året |
| efter, eft., AFT, tidligst, levede, nævnt, sidst i live | året | ukendt |
| før, BEF, senest, var †, var død | ukendt | året |
| ca., o., omkr., ABT, formentlig, vist nok, »?« | ukendt | ukendt |

Et bånd fjernes kun, når de sikre grænser viser, at det er umuligt. »Ca.« får ikke en fast bredde: bogen siger ikke, hvor bredt det er
(samme holdning som i `levetid`). Prisen er, at en grov udtræksfejl med »ca.« ikke længere skjules. Det rammer i dag kun det ene kendte par, og
læseren ser da bogens egne datoer. Forbehold efter årstallet (»1496, før 10. okt.«) gælder dagen og ændrer ikke året.

## Prøver

- »Detlef Reventlow« med 22 navnebrødre: alle kan nås, antallet vises, og et årstal indsnævrer.
- »grev christian ditlev«, »johan f. 1751« og »johan ludvig 1751-1801« giver træf på søgesiden og i begge vælgere.
- Mor † ca. 1575 og søn * 1581 beholder båndet og får en forbindelse; uden »ca.« fjernes det som i dag.
- Målt mod produktionens offentlige data før og efter: 270 har mor 718, og ingen andre bånd ændres.
- Web e2e: vælgeren med mange ens navne og et nulevende-svar.
