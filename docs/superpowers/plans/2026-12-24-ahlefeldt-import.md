# Ahlefeldt (DAA 1929): fra udtræk til importklar

**Mål:** alt til importen af Ahlefeldt er prøvet på en engangsbase, så kun projektejerens ja, prøvekopien og selve kørslen mangler.

**Spec:** [tillægget](../specs/2026-12-24-ahlefeldt-tillaeg-design.md) til [specen for ældre udgaver](../specs/2026-12-24-ny-udgave-bardenfleth-design.md).
Importværktøjerne bygges i [Bardenfleths plan C](2026-12-24-bardenfleth-c-importvaerktoejer.md) og genbruges.

## Roadmap

- **Roadmapmål og værdikædeled:** import af en ny slægt gennem evidenskæden, fra kildetekst til udgivet person.
- **Leverancetype:** data og små udvidelser af fælles værktøj. Ingen ny flade, DDL eller editionsnavngiven kode; det særlige ved 1929 er datafiler.
- **Læserværdi:** 1.380 personer i 15 linjer, forbundet med Reventlow gennem ægteskaber.
- **Færdigbevis:** hele kæden til `red_import_skrevet` på en engangsbase med tallene i opgave 5.
- **Erstatter:** det foreløbige udtræk fra forundersøgelsen, som ikke kan bindes til importens klausuler.

## Regler for alle opgaver

- Kun Claude må få bogteksten, heller ikke i review. Ingen bogtekst eller navne i repoet, en PR eller et issue. Alt privat ligger i `work_1929_ahlefeldt/` (0600).
- Ingen skrivning i prod. Engangsbasen er en ny klynge fra `tools/ci-lokalt/ci_lokalt.py`, aldrig port 5432.
- Afgørelser er data med begrundelse, aldrig post-id'er i koden.
- Fælles filer aftales med Bardenfleth-sessionen. Ingen merge til main, før deres udtræk er kørt.

## Opgave 1: Det fulde udtræk

Input, manifester og svarlager ligger i `work_1929_ahlefeldt/koersel/`; koden er frosset i `koersel/kode/`, så arbejde på grenen ikke stopper kørslen.

- [x] Klient, prompt og profil prøvet på 43 poster og slægtsteksten: 0 stop, 0 afviste oplysninger.
- [x] Klausulsættene er de samme i importkædens forberedelse: 1.381 af 1.381 (`scripts/byg_kaede.py`).
- [ ] Vent på, at Bardenfleths udtræk er færdigt uden fund, der kræver en ny prompt.
- [ ] Fire processer med hver sin adskilte postliste (`--kun`). En post, der stopper to gange, tages ud af sin liste og ses efter for sig.
- [ ] Én samlet kørsel uden `--kun` skriver svarfilen. **Bevis:** 0 nye kald, 1.380 poster og slægtsteksten.

## Opgave 2: Kontrol af udtrækket

- [ ] `scripts/proeve_kontrol.py` på alle poster. Hver uenighed med det første udtræk om fødsel, død eller antal vielser ses efter i bogens tekst og får en
  afgørelse med grund. Kategorier uden fejl i prøven (vielse uden dato, »var †« som grænse) tælles og efterprøves på 20 tilfældige poster hver.
- [ ] Oplysninger, som krydstjekket ikke bekræfter, og døde, som udtrækket mangler, står på en liste med svar. Beviset er 0 uden svar.
- [x] Prøvens 43 poster og slægtsteksten er læst mod bogen af en uafhængig Opus: 593 oplysninger, 26 forkerte (4,4 %), ingen af dem alvorlige, og ingen
  fødsel, død eller vielse sat på en forkert person. Prompten beholdes; fejltyperne fanges med reglerne nedenfor.
- [ ] Regler, der hver giver en liste med svar: »s. A.« og datoer uden årstal (nærmeste årstal før i klausulen), begravelse og dåb uden dato, der mangler,
  »var †« som »senest død«, kantet parentes sidst i posten som bopæl, et gods' årstal læst som floruit, og ægtefællens steder og godser i `mention.*`.
- [ ] Ny gennemgang af 60 poster: 40 tilfældige og de 20 længste. En forkert fødsel, død, vielse eller forælder, eller et gods eller embede sat på en forkert
  person, i mere end 1 % af posterne stopper planen, til årsagen er fundet.

## Opgave 3: Forældrepar

- [x] Børneklausulerne er læst med udkastets egen læsefunktion på en engangsbase (`scripts/foraeldre_proeve.py`): reglen finder 1.307 af 1.365 børns
  forælder og ingen forkert.
- [x] 48 børn i 11 flokke har erklærede par, og 14 afvigelser har svar med grund (`scripts/erklaer_par.py`, `lister/foraeldrepar.json`).
- [x] **Bevis:** 1.355 par, 319 af 321 flokke, alle med samme forælder som `segment_flok`, 0 åbne afvigelser. De 10 børn uden henvisning er de eneste uden.
- [ ] Svarene bindes om til kædens endelige id'er i opgave 5.

## Opgave 4: Listerne

Dannes af kædens egne grundlag efter opgave 2, ikke af det første udtræk. Tallene i tillæggets afsnit 4 er forventningen; en afvigelse forklares.

- [ ] Dødskort, par med to poster (`klynge` og `opret_ikke`), 14 korte stamfædre som samme person, vielser med to datoer og mødre pr. barn.
- [ ] Listen til Redaktionen: alt, importen med vilje udelader, med adresse, grund og hvad der skal gøres.
- [ ] Hver liste låses med sha256. Spørgsmålene i tillæggets afsnit 5 står med begge svar klar, så et nej ikke kræver ny kode.

## Opgave 5: Hele kæden på en engangsbase

Afhænger af plan C, opgave 9.

- [ ] Først de opdigtede tilfælde, 1929 tilføjer: to linjer med romertal, en stamfader, der også er barn i en anden linje, en post i to par, en henvisning
  uden slægtled, en med trykfejl og en flok uden henvisning. De lægges i plan C's test og kører i CI.
- [ ] Derefter bogen selv, lokalt og uden CI: fra kildetekst til `red_import_skrevet`, aktivering, læsning som gæst og fortryd.
- [ ] **Bevis:** 1.380 personer, 1.380 placeringer, 484 overskrifter, 15 linjer; antal familier, forældreled og forbindelser er dem, listerne giver.
  0 synlige rækker om de mulige nulevende, og 0 af deres navne i udgivne tekster. Fortryd efterlader basen uændret.
- [ ] Hvert trins tid måles. Over 60 sekunder lokalt undersøges, for prods grænse er 2 minutter.

## Opgave 6: PR'er og overdragelse

- [ ] Klargøringsgrenen og importværktøjerne merges hver for sig, når Bardenfleths tilsvarende er inde, tests er grønne, og reviewet er uden alvorlige fund.
- [ ] Slutreview af hele grenen, README og noter opdateret.
- [ ] Et kort overblik til projektejeren: spørgsmålene i afsnit 5, listernes sha256 og hvad der sker i prod.

## Ikke i planen

Prøvekopi af prod, dubletter mod databasen, DDL og importstart. De venter på 7b's og Bardenfleths import; prøvekopien er forhåndsgodkendt, resten er ikke.
