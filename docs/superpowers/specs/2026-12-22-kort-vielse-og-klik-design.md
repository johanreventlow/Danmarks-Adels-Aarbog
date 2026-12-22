# Kort: vielse som én række, og klik på livsrejsens punkter — design

Dato: 2026-12-22 · Projektejer (PE) godkendte retningen i chat 22/12.

## Hvorfor

1. Stedets boks på kortet viser i dag en vielse som to løse personrækker (»Conrad Georg Reventlow 1783« og
   »Friderica Sophia Rømeling 1783«). Læseren kan ikke se, at de hører sammen, eller at begivenheden er et ægteskab.
   PE: »Kunne man ikke i stedet skrive, at begivenheden var ægteskab mellem Conrad Georg og Sophia?«
2. På web kan man ikke trykke på punkterne i livsrejsen (personsidens kort i fuld skærm). PE vil kunne trykke og se
   relevante detaljer — og tilsvarende på andre kort, hvor det ikke allerede virker.

## Hvad findes i dag (målt 22/12)

| Kort | Tryk på punkt i dag |
|---|---|
| Web oversigtskort (`OverviewMapView` → `GeoMap`) | Boks med personer og godser (`KortStedBoks`); én deltager → direkte til siden |
| Web godslistens kort (`EstatesView:75`) | Direkte til godset |
| Web livsrejse (`PersonSide` → `ExpandableMiniMap` → `MapLightbox`) | **Intet** (beslutning 2026-07-05 »ren betragter«) |
| Web godssidens minikort (`EstatesView:177`, ét punkt = godset selv) | Intet |
| Mobil kortfane (`KortSkaerm`/`DaaKort`) | Ark med stedets indhold (`StedIndholdVisning`), begivenheder pr. person |
| Mobil livsrejse i fuld skærm (`LivsrejseKort`) | Alert med begivenhederne (»viet med X«) |
| Mobil besiddelseskort (`BesiddelserSkaerm`) | Direkte til godset |
| Mobil godssidens minikort | Intet (ét punkt) |

Vielsespunkter: `buildGeo` laver ét punkt pr. ægteskab (`unionId` = 'f' + family_id) med `partnere` = de **synlige**
partnere, sorteret (invariant 8). Navne hentes altid via modellen/`personNavn`, aldrig fra punktet.

## Afgørelser

1. **Vielse = én række (web og mobils kortfane).** Et vielsespunkt med to synlige partnere bliver én række:
   vielsessegl, »Conrad Georg Reventlow« / »og Friderica Sophia Rømeling« (hvert navn sit eget link), år og evt.
   bogens præcisering (»i slotskapellet«) under navnene. Rækken grupperes efter R1 og runde 1: på de sorterede partnere ved to synlige partnere, ellers på `unionId`. Med kun én synlig partner
   ser rækken ud som i dag (personrække). Fødsel, død osv. på samme sted bliver i personens egen række; en person kan
   altså stå både i sin personrække og i en vielsesrække.
2. **Ny kernefunktion til rækkerne; `kortStedDeltagere` røres ikke.** Seglets tal, hover-teksten og persontællingen
   bygger på den. Ny `kortStedRaekker(sted, { fokusPersonId? })` i `@daa/core` returnerer rækker af arterne `person`,
   `vielse`, `begivenhed` (kun fokus, se 4) og `gods`, sorteret efter første år og så navn.
3. **Genvejen »præcis én deltager → direkte til siden« (web `GeoMap`)** gælder kun, når stedet har præcis én række, og
   den er en person- eller godsrække. Et sted med kun én vielse åbner boksen.
4. **Livsrejse på web får klik** (ændrer beslutning 2026-07-05; ny linje i `docs/decisions.md`). `ExpandableMiniMap`
   og `MapLightbox` får valgfri `fokusPersonId` og `onVaelgPerson`, sat af `PersonSide`. Med fokus:
   - tryk på et punkt åbner altid boksen (aldrig genvejen — den ville sende læseren til siden, de står på);
   - fokuspersonens egne begivenheder vises som `begivenhed`-rækker med tekst pr. `GeoKind` (»Født 1749«, »Døbt«,
     »Død 1815«, »Begravet«, »Bisat«) og ikke som klikbare navne;
   - en vielse med fokuspersonen vises som »Viet med <ægtefælle>«, hvor ægtefællen er et link;
   - andre personers punkter (hvis nogen) vises som almindelige personrækker;
   - et hop til en anden person lukker lightboxen først og navigerer derefter.
   Begivenhedsteksterne pr. `GeoKind` flyttes fra mobilens `BEGIVENHED` til kernen og deles.
5. **Godssidens minikort (web og mobil) ændres ikke**: det har ét punkt, godset selv, og et tryk ville vise siden, man
   står på.
6. **Mobil**: kortfanens ark (`StedIndholdVisning` / `mobile/src/data/kort.ts`) får vielsesrækken som i 1. Mobilens
   livsrejse viser allerede detaljer (Alert med »viet med X«) og ændres ikke. Besiddelseskortet ændres ikke.

## Afgørelser efter Opus' spec-review (22/12) — går forud for afsnittet ovenfor ved uenighed

R1. **Vielsesrækkens nøgle er de sorterede `partnere`** (samme nøgle som fletningen i `kortSteder.ts` `deltager`),
    med `unionId` som reserve, når der ikke er to partnere. Samme par gift to gange på samme sted = én række (år-spænd
    fra begge). Præciseringen matches på samme nøgle. Test med samme par og to `unionId` på samme sted — på web
    og mobil, så de viser det samme.
R2. **Rækkerne bygges af `sted.originaler`** (rettet efter runde 1): stedets uflettede punkter, der har passeret
    periodefilteret, altid sat. `punkter` (flettede) bruges kun til segl, tal og filtre — fletningen ville ellers slå
    fødsel og dåb sammen. Præciseringen følger den konkrete begivenheds egen `detalje`; `sted.begivenheder` bruges ikke
    til rækkerne.
R3. **Escape:** boksens og rammens Escape-håndtering kalder `e.preventDefault()`; `MapLightbox`'s window-lytter
    ignorerer hændelser med `e.defaultPrevented`. Første Escape lukker boksen (både med fokus i boksen og på kortet),
    anden lukker lightboxen. Test begge.
R4. **Privatliv:** ægtefællen tages **kun** fra `p.partnere` (de synlige), aldrig fra `model.unionById`. Har en vielse
    ingen anden synlig partner end fokuspersonen, står der »Viet« + år uden navn og uden link. Uden fokus og med én
    synlig partner: personrække som i dag. Test.
R5. **Navne i lightboxen:** `ExpandableMiniMap` og `MapLightbox` får også `personNavn`, sat af `PersonSide` fra
    modellen (samme opslag som `OverviewMapView`).
R6. **Mobil er additiv:** `BegivenhedLinje`, `begivenhedLinjer` og `livsrejseBegivenheder` ændres ikke (livsrejse-
    Alerten læser dem). `StedIndhold` får et nyt felt `vielser` (bygget i `mobile/src/data/kort.ts` af de samme rå
    punkter, nøgle = sorterede synlige partnere); arket viser vielsesrækker derfra og udelader vielsen fra
    personlinjerne i visningen (en personlinje, der kun havde vielsen, vises ikke). `antalPersoner` uændret.
    Regressionstest af `livsrejseBegivenheder` og `begivenhedsTekst`. Lokal kopi gemmer `Geo`, ikke dette — ingen
    formatændring.
R7. **To implementeringer** (kernens `kortStedRaekker` til web; mobilens `kort.ts` til arket), holdt ens af det delte
    testtilfælde i R1.
R8. **Tilgængelighed:** web: vielsesrækken er `<div role="group" aria-label="Vielse 1783: X og Y">` med to `<button>`.
    Mobil: ingen `accessible` på forælder-`View`; hver `Pressable` får sin egen etiket (»Vielse 1783: X, gift med Y«).
R9. **`kortStedDeltagere`** erstattes af `kortStedRaekker` i boks og genvej og slettes, hvis den bliver død; ret dens
    tests. ~~Seglet viser fortsat 2 for et ægtepar, boksen én række — accepteret.~~ (Erstattet af R19.)
R10. Beslutningen »ren betragter« findes kun som kommentar (`MapLightbox.tsx:5-6`, `GeoMap.tsx:223`): ny linje i
    `docs/decisions.md` og ret begge kommentarer.
R11. **Fokus:** livsrejsen (`geo.byPerson[focusId]`) indeholder kun personens egne begivenheder og vielser med
    personen; `fokusPersonId` er den kanoniske id, `lifeJourney` bruger. Personrækker for andre forekommer ikke, men
    koden må gerne håndtere dem som almindelige rækker.
R12. **Navnerækkefølge i vielsesrækken:** alfabetisk efter visningsnavn (`localeCompare(…, 'da')`); i fokus står
    ægtefællen alene. `kortStedRaekker` tager en navne-callback til sortering og rækkefølge.
R13. **År:** spændet fra `p.aar` som boksen i dag.
R14. **Tekster:** kernen eksporterer mobilens verber uændret (`født, døbt, død, begravet, bisat, viet, gods`) som
    `BEGIVENHED_VERBUM`; mobil importerer dem (byte-identiske tekster). Web sætter stort begyndelsesbogstav: fokus-
    rækker »Født«, »Død«, vielse »Viet med <ægtefælle>«.
R15. Lightboxens eksisterende liste over begivenheder med præcisering bevares uændret (e2e
    `web/e2e/steder-detalje.spec.ts` afhænger af den).
R16. **Hop til anden person:** `onVaelgPerson` i lightboxen kalder `onClose()` og navigerer i samme handler (samme
    tick); `PersonSide` er keyed på `focusId`, så fokus lander på den nye sides normale startpunkt.
R17. Godssidens minikort (`EstatesView.tsx:177`) sender ingen `fokusPersonId`/`onVaelgPerson` og reagerer fortsat
    ikke på klik — test det. Grå (udaterede) steder får samme rækker.
R18. **Mobil har ingen egen vielseslogik** (runde 2, G1): arkets `StedIndhold.vielser` er kernens `kortStedRaekker`-vielsesrækker
    for det samlede sted (`samlKortSteder` med kortets periode og »uden årstal«), så web og mobil har samme nøgler, årsspænd
    og præciseringer. Det afgøres af den delte fixture `packages/core/src/__tests__/kortVielseFixtures.ts`, som web-, kerne- og
    mobiltests kører. `BegivenhedLinje`/`begivenhedLinjer`/`livsrejseBegivenheder` er uændrede (livsrejse-Alerten).
R19. **Seglets tal = rækkerne i boksen** (runde 4, projektejeren 22/12): en vielse tæller 1 (ikke antal partnere), en person
    med flere begivenheder på stedet 1, et gods 1. `KortStedSamlet.antal` er antallet af `kortStedRaekker(sted)` uden fokus;
    `antalPr {personer, vielser, godser}` fordeler dem. Klyngerne summerer `antal` som før. Hover og mobilens `stedTal` viser
    de ikke-tomme dele (`kortStedTalTekst`): »3 personer · 1 vielse · 2 godser«. Filterpanelets samlede personantal (»uden
    årstal«) er fortsat en personoptælling og er uændret. Mobilens `KortSted` får `vielser`; sorteringen følger `antal`.

## Krav

- Rækken er ikke én `<button>`, når den har to links (ugyldig HTML): web bruger en beholder med to knapper, mobil to
  `Pressable`. Rækken har en læsbar etiket til skærmlæsere (»Vielse 1783: X og Y«), da seglene har `alt=""`.
- Escape i boksen lukker kun boksen, ikke lightboxen.
- Private personer: navne via `personNavn`/modellen som i dag (»Ukendt person«); ingen nye datakald.
- Ingen databaseændring. »mobil:« følger med her.

## Ikke med

- Mobilens livsrejse-Alert gøres ikke til en rigtig boks.
- Ingen ændring af seglets tal, hover-tekst, klynger eller filtre.

## Opgaver (én PR, adskilte commits, test først)

1. Kerne: `BEGIVENHED_TEKST` (flyttet fra mobil) + `kortStedRaekker` med tests (vielse på unionId, én synlig partner,
   person med både fødsel og vielse, fokus-tilstand, sortering, gods).
2. Web: `KortStedBoks` renderer rækkerne (vielse med to knapper, fokus-tilstand); `GeoMap` genvej efter 3 og
   `fokusPersonId`-prop; tests.
3. Web: `MapLightbox`/`ExpandableMiniMap`/`PersonSide` får klik med fokus; Escape; hop lukker først; tests.
4. Mobil: kortfanens ark med vielsesrække; tests; fixtures/mocks for ændrede typer.
5. `docs/decisions.md` (ændring af 2026-07-05).

Verifikation: core-, web- og mobiltests, `ci_lokalt.py --typecheck`, fuld `ci_lokalt.py`, e2e lokalt.
