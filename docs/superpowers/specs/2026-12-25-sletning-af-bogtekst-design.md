# Sletning af bogens tekst fra en præsensliste — design (B1, #883)

Status: udkast 2026-12-25. Intet er bygget eller prøvet i en database; henvisninger til `schema.sql` er læst på `main` samme dag.

**Beslutning bag:** projektejeren valgte 2026-12-25, at bogens tekst fra en præsensliste skal kunne slettes sammen med profilen, og at det bygges før den første import (`docs/decisions.md`).
Opgaven er B1 i [planen](../plans/2026-12-25-praesenslister-tillaeg.md) og bygger oven på [den fulde personsletning](2026-11-14-fuld-personsletning-design.md).

**Rækkefølge:** B1 rører ikke de funktioner, Bardenfleths gren (PR 901) ændrer, efter en gennemlæsning af grenens funktionsnavne. Den venter derfor kun på 7b's første import.

**Roadmap:** tillægget (#883) er næste mål efter 7b's første import. B1 er en forudsætning for det: uden den må ingen liste importeres.

## 1. Hvad der skal ske

En redaktør sletter en person helt, som i dag. Bagefter kan heller ikke bogens tekst om personen læses noget sted i databasen, når teksten kommer fra en præsensliste. Andre personer
i samme post beholder deres profil og deres oplysninger.

Det skal også virke for en person, der **står i listen, men ikke har en profil** hos os, fx fordi kortet blev afvist. Teksten er der jo stadig.

## 2. Løsningen: teksten dækkes, rækkerne bliver

Hvert tegn i teksten om personen erstattes af `█`. Rækken, dens nøgler, sidetal og tegnpositioner er uændrede.

| Mulighed | Vurdering |
|---|---|
| **A. Dæk teksten med lige så mange tegn** | **Valgt.** Alle positioner passer stadig, også for de andre i samme post, og ingen fremmednøgle rammes. Kan kontrolleres af databasen: en ændring må kun *dække*, aldrig skrive nyt |
| B. Slet rækkerne | Fravalgt. En post holdes af omtaler, fortolkninger, klausuler og placeringer, også andres. Enten mister ægtefælle og forældre deres kilde, eller også skal hele kæden skrives om |
| C. Gem aldrig teksten, kun en kontrolsum | Fravalgt. Så kan en redaktør ikke se, hvad en påstand bygger på, og kæden kræver teksten |
| D. Hold teksten ude af godkendelser og hændelser fra starten | Fravalgt som løsning alene: de fælles skrivere sammenligner godkendelsen med det, der skrives, og 7b bruger dem. Tillæggets **egne** nye skrivere må ikke lægge bogtekst i deres hændelser (regel til B4 og B5) |

At dække frem for at slette betyder også, at reglen fra 2026-11-14 om, at ingen af bogens tabeller må stå på personsletningens tilladelsesliste, **ikke ændres**. Det, der ændres, er
sætningen »UPDATE forbliver forbudt uden undtagelse«.

## 3. Hvad der dækkes

»Personens kildepersonas« er dem, der er bundet til profilen, i alle lister. Står personen uden profil, er det den ene kildepersona, redaktøren peger på.

| Hvor personen står | Hvad der dækkes |
|---|---|
| **Personens egen post** | Hele posten, også det, der står om ægtefælle og forældre. Deres egne påstande og sidehenvisninger bliver |
| **En andens post** (som barn, ægtefælle eller forælder) | Hver klausul, der har personens omtale eller er bevis for en fortolkning, personen er part i. Resten af posten bliver |
| **En overskrift** med personens navn | Hele overskriften |
| **En andens post uden klausul om personen** | Omtalen selv, og posten kommer på kontrollisten |

- **Kontrollisten.** Forhåndsvisningen viser de poster, hvor et af personens navne stadig står efter dækningen, og de kildepersonas i lister, der ligner personen, men ikke er bundet. Redaktøren kan
  vælge at dække en hel post. Valget indgår i forhåndsvisningens kontrolsum.
- **Flere udgaver af teksten.** Er en post rettet (`source_observation_text`), dækkes den gældende tekst efter reglerne ovenfor, og alle ældre udgaver og ældre klausulsæt helt.

| Sted i databasen | Hvordan |
|---|---|
| `verbatim_text` i `source_record_occurrence`, `source_observation`, `source_observation_text`, `source_mention` | Samme tegnpositioner i alle fire. `physical_fingerprint` og `structural_fingerprint` beregnes på ny af den dækkede tekst |
| `interpretation.value` og `decision_evidence` | Alle versioner af fortolkninger om personen, og relationer, personen er part i |
| `reimport_event.payload` | Hændelser for personens egen post og persona: alt undtagen nøglerne nedenfor. Hændelser for andres berørte poster: kun postens tekst, og den helt |
| `reimport_authorization.authorized_elements` | Samme elementer efter samme regel |
| `evidence` i anker-, revisions-, placerings-, promotions- og klausulrækker, `basis` i kandidatrækker | Fritekst, når rækken hører til personens kildepersona eller egen post |

**I JSON er udgangspunktet, at alt dækkes.** Kun nøgler på en lukket liste bliver stående, og kun når værdien er et id, en version, en position eller et fast ord: det, senere læsere bruger
(`source_record_key`, `source_persona_id`, `interpretation_key`, `binding_id`, `event_id`, `predicate`, id'erne i `result_receipt` m.fl.). Tal uden for listen bliver `null`, for et årstal er også
en oplysning. En ny nøgle er dermed dækket, til nogen har taget stilling til den.

**Korte kontrolsummer kan gættes.** En kontrolsum af et navn eller en dato kan efterprøves ved at gætte. Derfor beregnes `after_sha256` og de øvrige summer i en dækket række på ny. Importens
samlede kontrolsummer (manifest og godkendelse) bliver: de dækker hele listen og afslører ingen enkelt person.

## 4. Værnene

- **Kun kilder, der er mærket.** En ny privat tabel, `private.bogtekst_sletbar(source_id, grund, oprettet_at)`, siger, hvilke bøger reglen gælder. Den skrives kun ved en ceremoni, når kilden oprettes, og kan ikke
  ændres bagefter. Den er valgt frem for et felt i skriverprofilen, fordi Bardenfleths gren ændrer profilens kontrol. Et tillæg kan ikke begynde, hvis kilden ikke er mærket (regel til B3).
- **Kun i netop den sletning.** Som ved personsletningen skrives en liste (transaktion, forbindelse, tabel, nøgle) før ændringen, og den tømmes, før funktionen er færdig.
- **Kun dækning.** `reject_evidence_mutation` og `reject_reimport_writer_mutation` slipper en `UPDATE` igennem, når rækken står på listen, kilden er mærket, og en funktion har efterprøvet, at den nye
  række er den gamle med tegn erstattet af `█` (i JSON: samme nøgler, og hver værdi er uændret, dækket eller `null`), og at kun de nævnte kolonner er ændret. Bogens ord kan altså dækkes, men aldrig
  omskrives. DELETE og TRUNCATE er uændrede.
- **Godkendelsen** har ikke noget værn mod ændring i dag; den ændres kun fra samme funktion.
- **En dækket post er lukket.** Nye omtaler, tekstrettelser og klausulsæt på den afvises med `BOGTEKST_DAEKKET`.

## 5. Indgange

| Funktion | Ændring |
|---|---|
| `red_slet_person_helt_preview`, `red_slet_person_helt` | Forhåndsvisningen får en del om bogens tekst: antal dækkede poster pr. liste, kontrollisten og **hvad der bliver stående fra bøger, der ikke er mærket**. Dækningen sker i samme transaktion som sletningen |
| Ny: `red_slet_kildeperson_tekst_preview`, `red_slet_kildeperson_tekst` | For en person uden profil. Kun redaktion; afviser, hvis kildepersonaen er bundet til en profil |

- **Låsene er dem, personsletningen allerede tager**, udvidet med de berørte lister og poster i samme orden. Andres poster er nye i låsemængden.
- **Åben import.** Er listens import skrevet, men ikke udgivet, afvises sletningen med besked om at fortryde importen først. Efter udgivelsen lukker sletningen listens fortrydelse, som i dag (T6).
- **En fortrudt import** lader i dag teksten stå. Den kan derfor også slettes gennem funktionen for personer uden profil. Om en fortrudt liste skal kunne dækkes samlet, er udeladt, til der er et behov.
- **Medierne og siden i appen** er uændrede. Redaktionens skærm viser `█` i køen over kildepersoner; en pænere tekst er en senere webopgave.

## 6. Når den næste liste kommer

En slettet nulevende står også i den næste præsensliste. Uden en regel bliver personen oprettet igen.

- **Regel til N1 i tillægget:** en ny person, hvis forælder eller ægtefælle har en dækket post eller klausul i en ældre liste, er altid et kort: »Her er tidligere slettet en tekst. Skal personen oprettes?«
  Reglen bruger kun, at noget *er* dækket, og gemmer ikke, hvem det var.
- **Grænse:** er personen uden kendt familie i listen, fanger reglen det ikke. Så standser N3 (ingen løse personer) oprettelsen.
- **De ældre lister** importeres efter 2012-14. Samme regel gælder, uanset hvilken vej i tiden der importeres.
- **Fravalgt:** en liste over slettede personer. Projektejeren fravalgte 2026-11-14, at der står noget tilbage om en slettet.

## 7. Det, der bliver tilbage

| Hvor | Hvad | Hvad der gøres |
|---|---|---|
| **Stamtavler** | Bogens tekst om personen, efter beslutningen 2026-11-14 | Åbent, se afsnit 9. Forhåndsvisningen siger det tydeligt |
| Databasens sikkerhedskopier | Den gamle tekst | Ældes ud (højst 90 dage for egne kopier). Står i vejledningen |
| Databasens egne filer | Den gamle række, til PostgreSQL har ryddet op | Vejledningen kører `VACUUM` på de berørte tabeller |
| Projektejerens computer | `work_praesensliste_*`, arket og basis til næste liste | Et lille lokalt værktøj fjerner personen fra dem; en opgave i planen for B1 |
| Den trykte bog og PDF'en | Alt | Uden for vores rækkevidde |
| Databasen | At en post er dækket, dens længde og sidetal, og at kildepersonaen er afvist | Kan kun ses af redaktionen |

## 8. Bevis

Alt med opdigtede personer i en syntetisk testbase:

1. **Ingen steder.** En liste med særlige, opdigtede ord importeres. Én person slettes. En søgning, der læser **alle** tekst- og JSON-kolonner i `public` og `private` fra kataloget, finder ingen af ordene.
   Søgningen kender ikke afsnit 3, så et glemt sted gør den rød. Den køres også på personer uden profil.
2. **De andre.** Alle andre rækker er ens før og efter, bortset fra dækkede tegn. Ægtefællens, barnets og forælderens profil og kilder vises som før for gæst, medlem og redaktør.
3. **Værnet.** Databasen afviser at ændre ét bogstav til et andet, at dække uden for en sletning, at dække en post i en bog, der ikke er mærket, og at slette rækken.
4. **Kontrolsummer.** Ingen sum i de berørte rækker er summen af et af de slettede ord eller af den gamle række.
5. **Læserne.** Hver funktion, der læser `payload`, `authorized_elements` eller `verbatim_text` efter afsluttet import, køres på en dækket post og svarer uden fejl. Listen laves fra kataloget.
6. **Samtidighed.** Sletning mod udgivelse af et tillæg, mod en tekstrettelse og mod en anden sletning i samme post. Ingen baglås.
7. **Næste liste.** Den slettede person giver et kort og bliver ikke oprettet.
8. **Tid.** Under redaktørens grænse på 8 sekunder på en liste i fuld størrelse.
9. **7b uændret.** 7b's tests og testvektorer er ens, og `person_purge_tilladte_tabeller()` er uændret.

Ændringen i prod kræver sit eget ja, efter en prøve på en lokal kopi.

## 9. Spørgsmål til projektejeren

| Spørgsmål | Anbefaling |
|---|---|
| **Skal det også gælde nulevende i stamtavlerne?** Stamtavlen 2018-20 har egne poster om 46 nulevende (`docs/database-historik.md`, 149b). I den lokale prøve mod den stamtavle var alle personer i Reventlows lister kendt i forvejen. Slettes en af de 46, bliver stamtavlens tekst stående, selv om listens er væk | **Ja, for personer, der er nulevende, når de slettes.** Ellers indfrier B ikke det, det blev valgt for. Teknisk er det samme løsning med et mærke mere, men stamtavlens poster er længere, har udgivne biografier og skal prøves for sig. Listerne behøver ikke vente på den prøve |
