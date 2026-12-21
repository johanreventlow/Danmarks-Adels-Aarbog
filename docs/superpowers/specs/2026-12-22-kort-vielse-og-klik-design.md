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
   bogens præcisering (»i slotskapellet«) under navnene. Rækken grupperes på `unionId`. Med kun én synlig partner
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
   - en vielse med fokuspersonen vises som »Gift med <ægtefælle>«, hvor ægtefællen er et link;
   - andre personers punkter (hvis nogen) vises som almindelige personrækker;
   - et hop til en anden person lukker lightboxen først og navigerer derefter.
   Begivenhedsteksterne pr. `GeoKind` flyttes fra mobilens `BEGIVENHED` til kernen og deles.
5. **Godssidens minikort (web og mobil) ændres ikke**: det har ét punkt, godset selv, og et tryk ville vise siden, man
   står på.
6. **Mobil**: kortfanens ark (`StedIndholdVisning` / `mobile/src/data/kort.ts`) får vielsesrækken som i 1. Mobilens
   livsrejse viser allerede detaljer (Alert med »viet med X«) og ændres ikke. Besiddelseskortet ændres ikke.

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
