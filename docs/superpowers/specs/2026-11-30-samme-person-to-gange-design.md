# Personside: omtale med henvisning lægges ind under egen post (#541)

Status: godkendt 30/11 (udkast 4, revideret efter Opus-review 3). Udkast 3 skjulte hele faktatyper, og det kunne skjule
bogens ord. Nu gælder reglen pr. værdi. Bygges oven på #539 (#537), fordi begge ændrer
`packages/core/src/editionFacts.ts`. Eksemplerne er opdigtede.

## Hvorfor hun står to gange

Stamtavlen beskriver ægtefællen i hver ægtefælles post. Når to fra slægten gifter sig, gentager hver post den andens
data og henviser til hovedopslaget:

- 2018-20: »… Gift 1820 med Marie Sophie komtesse af Lund, * 3. maj 1801 … **(se nr. 114)**«.
- 1939: »… g. m. Comtesse Marie Sophie Lund **(se S. 69)**«.

Importen fulgte ikke henvisningen. Den oprettede en ny person for omtalen, som senere blev koblet med samme_som. Derfor
viser personsiden fakta fra både egen post og omtalen.

## Målt i prod 30/11 (kun antal, alle afdøde)

37 grupper (person × udgave) har flere rækker i samme udgave. »Egen post« = rækkens koordinat
(`public_person_source_coordinates`, klientens `udgaveForPersonRaekke`) er udgaven.

Der er 16 grupper med præcis én egen post. Deres 16 omtaler:

- **Henvisninger:** de 14 omtaler, der har fakta, henviser alle til egen posts nummer eller trykte side. De 2 sidste
  er 1939's oversigtstekst uden fakta.
- **Datoer og titler:** fødsel, dåb, død og titel har samme dato eller værdi i alle 15 tilfælde.
- **Navne:** i 11 af 14 står egen posts navn ordret i omtalens navn (ægtefælle-formen: + slægtsnavn, titel eller
  »til <gods>«). 3 er reelle forskelle i bogens tekst (»Margrethe« / »Margarethe«, »Einert (Einar)«, »(Benny)«).
- **Fødenavn** (10) står kun i omtalen. Det er #521-artefakter, som #537 variant A skjuler.
- **Hovedrækken:** omtalen er aldrig kanonisk række, så H1 og leveår viser aldrig ægtefælle-formen.
- **Omstridte fakta:** ingen. 10 fakta har flere påstande (#521-rensninger).
- **Koordinater:** 0 rækker har mere end én koordinat. 0 rækker uden koordinat citerer to udgaver.

De 17 grupper med to egne poster og de 4 kun med omtaler er udenfor.

## Regel

Personen skal have **præcis én egen post** i udgaven U: én række `pid` med `udgaveForPersonRaekke[pid] === U`.
En **omtale** er en anden af personens rækker med udgave U (via citation) og uden egen koordinat.

Et faktum O fra en omtale **lægges ind under** egen posts faktum E af samme type, når **alle** fire betingelser
holder:

1. O og E har begge art `egen` (udgavens egne ord), har ikke-tom værdi, er ikke omstridt og har ingen `andre`
   udsagn.
2. E's værdi **dækker** O's værdi efter typens regel:
   - **datotyper** (fødsel, dåb, død, begravelse): samme `date_min`, `date_max` og `date_qualifier` (tom = `exact`)
     og `date_certainty` (tom = `certain`). O's viste (opløste) tekst skal desuden være ens med E's eller stå ordret i
     E's tekst (`staarITeksten`). Slutreview 30/11: genvejen »O uden tekst« er fjernet, for de strukturerede felter
     kan afvige fra teksten (en opløst »s.d.«, et »omkr.« uden kvalifikator).
   - **navn:** E's værdi står ordret i O's værdi med ordgrænse, og store og små bogstaver skal være ens. **Hvert ord
     i overskuddet** skal desuden være ét af disse (stramning 30/11, projektejeren, skærpet efter slutreview):
     - et af småordene »af«, »til«, »de«, »von«, »zu«, »der« og »født« (fast liste, så tilnavne som »den yngre« og
       OCR-fejl ikke skjules),
     - en adelstitel efter `erAdelsTitel` (»komtesse«, »Comtesse«, »Greve«),
     - ordet lige efter »til« (godset: »til Glasau«). Efter »af«, »de« og »von« skal ordet være slægtsnavnet, for en
       fremmed slægt (»Marie von Holstein«) ville ellers give et falsk »✓ også i« i den anden udgave,
     - et ord i slægtens navn (`slaegtsnavn` i input, fra `model.slaegtsnavn`) eller efternavnet (sidste ord) i et
       af udgavens egne fødenavne.

     Overskuddet er det, der står før og efter E i O. Omtalen er så egen posts navn plus ægtefælle-formen. Et ekstra
     fornavn (»Anna« mod »Anna Marie komtesse af Lund«) dækkes ikke, og det samme gælder en rangtitel uden for
     adelstitlerne (»Geheimekonferensraad«). Begge vises som i dag. Målt i hånden 30/11 på de 11 navne, hvor E står i
     O: 10 dækkes, mens 1 med »Geheimekonferensraad« vises fortsat. Uden slægtsnavnet ville kun 6 dækkes.
   - **alle andre typer**, også titel og dekoration: `faktaVaerdierEns` (ens efter dagens regel).
3. Der må ikke være en uopløst relativ dato i O eller E.
4. Der er valgt en udgave. `valgt == null` er uændret.

Et faktum, der lægges ind, vises ikke som egen linje, og det indgår ikke i U's pulje til andre udgavers noter og
»Kun i …«. **Alt andet fra omtalen vises som i dag.** Det gælder uenighed, redaktørfakta, tomme og omstridte fakta,
typer, som egen post mangler, og de 3 navnevarianter. En uoverensstemmelse kan derfor aldrig forsvinde.

**✓-reglen:** kun dækkede værdier fjernes fra puljen. En dækket værdi siger det samme som hovedopslaget, eller det
samme med ægtefælle-formens tillæg. En anden udgaves note kan derfor kun blive kortere: »DAA 1939 skriver: Sophie …;
Sophie … Reventlow« bliver til »DAA 1939 skriver: Sophie …«. Den kan aldrig komme til at skjule en afvigende værdi.
Navnet er den eneste type, hvor »dækker« er mere end »ens«. Derfor står det i beslutningen.

**Kilder:** egen posts linje viser egen posts kilder. Omtalens kilde (ægtefællens post) falder bort fra linjen. Det
er acceptabelt, fordi omtalens tekst står i ægtefællens biografi på dennes side.

## Placering (V3)

I `fakta()` i core, **efter** opløsningen af relative datoer. `referencer` beregnes på de ufiltrerede fakta, så en
dåb på omtalens række beholder sin reference. Filteret ligger **før** `medFornavne`, `linjerFor`, `puljer` og
»Kun i …«.

Uden for reglen:
- `relativeDatoer`, som er et måleværktøj og viser alle rækker,
- `godserIUdgave`,
- H1, leveår og statuslinjen. Ifølge målingen viser de aldrig omtalen.

Web og mobil ændres kun ét sted hver: de giver `slaegtsnavn: model.slaegtsnavn` med til `byggUdgaveFakta`
(`web/src/components/personVisning.tsx`, `mobile/src/data/personUdgave.ts`). Feltet er valgfrit. Uden det gælder kun
fødenavne som slægtsnavn.

## Tests

Fixtures er opdigtede.

- Én egen post + omtale:
  - navn i ægtefælle-form → én linje,
  - dato uden sted → én linje,
  - samme titel → én linje,
  - anden dato → to linjer,
  - navnevariant (»Margrethe« / »Margarethe«) → to linjer,
  - ekstra fornavn (»Anna« / »Anna Marie komtesse af Lund«) → to linjer,
  - rangtitel uden for adelstitlerne foran navnet → to linjer,
  - slægtsnavn alene (»Anna« / »Anna Lund«) → én linje med `slaegtsnavn`, to linjer uden,
  - »til <gods>« efter slægtsnavnet → én linje,
  - omtale med en type, egen post mangler → vises,
  - egen posts faktum er et redaktørfaktum → omtalen vises,
  - omstridt → vises.
- 0 og 2 egne poster → uændret.
- Den anden udgaves omtale (dækket) indgår ikke i noten, en udækket gør.
- ✓ kun ved ens hovedopslag.
- `valgt == null` → uændret.
- **Ny invariant på rå rækker (V1):** hvert faktum fra en omtale, der ikke vises som linje eller indgår i en pulje,
  er dækket (regel 1-3) af et `egen`-faktum på egen post i samme udgave. Oraklet bygges af input-rækkerne, ikke af
  `byggUdgaveFakta`.

## Beslutning

Trin 6e §5.2 og §5.3 (uens værdier og uenighed inden for samme udgave står som hver sin linje) får en undtagelse: et
faktum i en omtale med henvisning til egen post i samme udgave, som egen post dækker, er ikke et selvstændigt udsagn.
Det skrives i `docs/decisions.md`.

## Rodårsag (separat spor)

Importen bør følge »(se nr. N)« og »(se S. N)« og ikke oprette en ny person for en ægtefælle med egen post. Det hører
under genimport-styringen og står i #541.

## Uden for

- De 17 + 4 grupper.
- #543.
- Ægteskabsnumre (232, 784).
