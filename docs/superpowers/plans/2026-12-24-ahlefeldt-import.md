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
- [x] Bardenfleths udtræk er færdigt uden fund, der kræver en ny prompt.
- [x] `genbind_svar.py` kørt på prøvens rigtige svar: 114 svar flyttet til et andet kilde-id, alle oplysninger ens, alle person-id'er skiftet.
- [x] Prøvens 43 svar gennem forslagsmanifestet og S3 på en engangsbase. Reviewet anbefalede det før det fulde udtræk; det køres samtidig, så en fejl, der
  kræver ny prompt, stopper kørslen.
- [x] Fire processer med hver sin adskilte postliste (`--kun`). En post, der stopper to gange, tages ud af sin liste og ses efter for sig.
- [x] Én samlet kørsel uden `--kun` skriver svarfilen. **Bevis:** 0 nye kald, 1.380 poster og slægtsteksten.

## Opgave 2: Kontrol af udtrækket

- [ ] `scripts/proeve_kontrol.py` på alle poster. Hver uenighed med det første udtræk om fødsel, død eller antal vielser ses efter i bogens tekst og får en
  afgørelse med grund. Kategorier uden fejl i prøven (vielse uden dato, »var †« som grænse) tælles og efterprøves på 20 tilfældige poster hver.
- [ ] Oplysninger, som krydstjekket ikke bekræfter, og døde, som udtrækket mangler, står på en liste med svar. Beviset er 0 uden svar.
- [x] Prøvens 43 poster og slægtsteksten er læst mod bogen af en uafhængig Opus: 593 oplysninger, 26 forkerte (4,4 %), ingen af dem alvorlige, og ingen
  fødsel, død eller vielse sat på en forkert person. Prompten beholdes; fejltyperne fanges med reglerne nedenfor.
- [ ] Regler, der hver giver en liste med svar: »s. A.« og datoer uden årstal (nærmeste årstal før i klausulen), begravelse og dåb uden dato, der mangler,
  »var †« som »senest død«, kantet parentes sidst i posten som bopæl, et gods' årstal læst som floruit, og ægtefællens steder og godser i `mention.*`.
- [x] Ny gennemgang af 60 poster: 20 tilfældige, de 20 længste og 20, som Opus afgjorde. Kontrollanten læser først bogens tekst og skriver selv fødsel, død,
  vielser, godser og embeder ned og sammenligner derefter med svarene; Opus afgør også uenigheder i udtrækket og må ikke kontrollere sit eget svar. En forkert fødsel, død, vielse eller forælder, eller et gods eller embede sat på en forkert
  person, i mere end 1 % af posterne stopper planen, til årsagen er fundet.

## Opgave 3: Forældrepar

- [x] Børneklausulerne er læst med udkastets egen læsefunktion på en engangsbase (`scripts/foraeldre_proeve.py`): reglen finder 1.307 af 1.365 børns
  forælder og ingen forkert.
- [x] 48 børn i 11 flokke har erklærede par (`scripts/erklaer_par.py`, `lister/foraeldrepar.json`): 41 i 8 flokke, hvis egen henvisning er trykt forkert, og
  7 i 3 flokke, som en anden henvisnings trykfejl også peger på. 14 afvigelser har svar med grund: de 10 børn uden henvisning og 4 forældre.
- [x] **Bevis:** 1.355 par, 319 af 321 flokke, alle med samme forælder som `segment_flok`, 0 åbne afvigelser. De 10 børn uden henvisning er de eneste uden.
- [x] **Uafhængigt af rettelsesfilen** (`scripts/par_uafhaengig.py`): i alle 321 flokke følger rækkefølgen forældrenes. Af parrene med begge fødselsår er ét
  urimeligt; det er set efter i bogen. Alle tre læsninger har årstallet, så det er en trykfejl i bogen, og forælderen er rigtig.
  Det kommer på listen til Redaktionen.
- [ ] Svarene bindes om til kædens endelige id'er i opgave 5.

## Opgave 4: Listerne

Dannes af kædens egne grundlag efter opgave 2, ikke af det første udtræk. Tallene i tillæggets afsnit 4 er forventningen; en afvigelse forklares.

- [ ] Dødskort, par med to poster (`klynge` og `opret_ikke`), 14 korte stamfædre som samme person, vielser med to datoer og mødre pr. barn.
- [ ] Listen til Redaktionen: alt, importen med vilje udelader, med adresse, grund og hvad der skal gøres.
- [ ] Hver liste låses med sha256. Spørgsmålene i tillæggets afsnit 5 står med begge svar klar, så et nej ikke kræver ny kode.

## Opgave 5: Hele kæden på en engangsbase

Afhænger af plan C, opgave 9.

- [ ] Først de opdigtede tilfælde, 1929 tilføjer: to linjer med romertal, en stamfader, der også er barn i en anden linje, en post i to par, en henvisning
  uden slægtled, en med trykfejl og en flok uden henvisning, en stamfader, der selv bærer en vielse med en anden post, og en ægtefælle med `opret_ikke`. Hver række i
  tillæggets afsnit 4 har mindst ét tilfælde. De lægges i plan C's test. Kædeprøverne kører kun lokalt (`proev_udkast.py --fuld`), ikke i CI.
- [x] Derefter bogen selv, lokalt og uden CI: fra kildetekst til `red_import_skrevet`, aktivering, læsning som gæst og fortryd.
- [ ] **Bevis, som mængder og ikke kun antal:** hver post har sin person; barn og forælder er præcis parrene i `lister/foraeldrepar.json`, barn og mor præcis
  listens, og fødsel og død pr. post er svarfilens. 484 overskrifter og 15 linjer. Ægtefæller uden egen post tælles for sig.
- [x] 40 tilfældige dødskort læses mod bogen. En nulevende vist som død er den dyreste fejl, så ét forkert kort stopper planen.
- [ ] 0 synlige rækker om de mulige nulevende, og 0 af deres navne i udgivne tekster. Fortryd efterlader basen uændret.
- [ ] Hvert trins tid måles som en grov advarsel; prods grænse er 2 minutter, og prøvekopien giver det rigtige tal.

## Opgave 6: PR'er og overdragelse

- [ ] Klargøringsgrenen og importværktøjerne merges hver for sig, når Bardenfleths tilsvarende er inde, tests er grønne, og reviewet er uden alvorlige fund.
- [ ] Slutreview af hele grenen, README og noter opdateret.
- [ ] Et kort overblik til projektejeren: spørgsmålene i afsnit 5, listernes sha256 og hvad der sker i prod.

## Ikke i planen

Prøvekopi af prod, dubletter mod databasen, DDL og importstart. De venter på 7b's og Bardenfleths import; prøvekopien er forhåndsgodkendt, resten er ikke.

## Krav til importstart (til den, der bygger den for de nye bøger)

- **15 minutters tidsgrænse på alle trin.** `tools/7b-importstart/importstart.py` giver den kun til `skjul` og `fortryd`; dens egne skrivninger og `udgiv` kører med prods 2 minutter.
  Kædens egen runner har fået grænsen, men `importstart.py` kalder `apply_reimport.R` direkte. Målt på en belastet maskine: afslutningen af et batch op til 79 sekunder.
- **Dækningskontrollen** (`private.import_daekning`) kaldes med `SET LOCAL enable_nestloop=off`; ellers tager den minutter i stedet for under et sekund.
- **Skrivningen af navne og datoer** (`s7a`) er én transaktion. Hastighedsrettelsen er i prod (§128); trinnet skal tidsmåles på en kopi af prod før importen.
- **7b's fil rettes ikke, før 7b er udgivet.** Udgivelsen er bundet til kodens sum, og `run_import_chain.py` er med i den.
- **Bagefter i Redaktionen:** ægtefæller uden brugbart navn, forældre til 10 børn (overskriften nævner begge, faderens post gør ikke), mødre fra fede titler og forbindelser mellem dubletter.

## Rækkefølge i prod og to ekstra kontroller (projektejeren, 2026-12-27)

Køreplanen med kommandoerne står i [runbooken](../../runbooks/2026-12-27-ahlefeldt-import.md).

Bardenfleth importeres først, så Ahlefeldt, og derefter tillæggets databaseændring (PR 976). Ahlefeldts sidste prøve køres på en kopi af prod, der er lavet,
efter at Bardenfleth er importeret. Fra den prøve, til Ahlefeldt er importeret, ændres databasens funktioner og importværktøjerne ikke.

- [ ] **Hastighed, før Ahlefeldt udgives.** Søgning, stamtræ og slægtskab måles på kopien før og efter aktiveringen, både som gæst og som medlem. Gæstens kald
  afbrydes i prod efter 3 sekunder. Tager et kald mere end 1,5 sekund på kopien, eller er tiden mere end fordoblet og over 0,1 sekund, lægges tallene frem for projektejeren
  før udgivelsen. Værktøjet er `tools/maal-import-hastighed/maal.py`; det måler både databasens kald og regnetiden i appens egen kode. En hurtig måling tæller kun, når kaldet også har givet et rigtigt svar. Importen er skjult for læserne imens.
- [ ] **Fortrydelse, før tillæggets databaseændring lægges i prod.** På en lokal kopi vises det, at en bog, der er udgivet med de nuværende funktioner, stadig kan
  skjules og fortrydes helt, når tillæggets blok er lagt ovenpå, og at kun bogens egne rækker er væk. Er det ikke vist, venter ændringen, til de 14 dage, hvor
  Bardenfleth og Ahlefeldt kan fortrydes, er gået. Prøven hører til PR 976 og bruger det commit, bøgerne er importeret med. Den dækker også en bog, der er skjult, når blokken lægges på.
- [ ] **Ingen af de to bøger må være skjult, når tillæggets databaseændring lægges i prod.** `udgiv` kræver de funktioner, facit er målt med, så en bog, der
  skjules bagefter, kan ikke udgives igen uden et nyt facit (`BOG_FUNKTIONER`). `skjul` og `fortryd` har ikke det krav.
