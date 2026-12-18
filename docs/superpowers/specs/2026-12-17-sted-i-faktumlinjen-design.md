# #687: stedet i personsidens faktumlinje — design og plan

Dato 2026-12-17 · issue #687 · projektejerens valg 17/12: **vej C** (ingen databaseændring). Web og mobil samtidig.

## Hvorfor

Personsidens faktumlinje viser dato og tekst, men ikke stedet. Stednavnet ses kun i Livsrejse og på kortet og kun med
koordinat; den 7/12 lå 670 fakta på steder uden punkt mod 1.259 med punkt. Læseren skal se fx
»Bisat 29. juni 1700 · Slesvig Domkirke (koret)«.

## Approaches (overvejet)

- **A. Udvid `public_person_facts` med sted og detalje.** Ét kald, men anon-RPC'en skal ændres i prod (DDL,
  opgraderingstest, anon-bevis). Fravalgt 17/12.
- **B. Ny anon-RPC kun til steder.** Ny anon-grant og et ekstra kald. Fravalgt.
- **C (valgt). Klienten henter steder fra eksisterende, anon-læsbare kilder** (`fact.sted_id`, `place.navn`, view
  `fact_steddetalje`) parallelt med `public_person_facts`; kernen sætter stedet på linjen. Ingen DDL; synligheden er den
  eksisterende RLS på `fact`/`fact_stedform`/`place_navneform` (levende og skjulte giver ingen række).

## Design

Revideret efter to Opus-reviews 17/12 (spec: V1–V4; re-review: I1–I3, M1–M7) og projektejerens valg 17/12 om fakta
uden værdi (»vis dem«).

**Målt i prod 17/12 (læsning, afdøde personers personfakta):**
- 1.538 personfakta har et sted. 6 peger på et sted af typen `relativ_henvisning`. 0 har tomt stednavn.
- 104 har sted, men hverken dato eller tekst i den valgte påstand (96 begravelse, 5 død, 2 dåb, 1 fødsel). De får i dag
  ingen linje.
- Af de 104 har 41 et andet faktum af samme type i personens samme_som-gruppe (alle i en anden medlemsrække, dvs. en
  anden udgave). 23 af de 41 har en værdi der (15 med samme sted, 8 med andet sted, 1 uden sted); 12 er selv tomme med
  et andet sted. Med reglen i V3 nedenfor bliver 81 af de 104 til nye linjer; de 23 forbliver som i dag.
- 0 tilfælde af samme person, faktatype og værdi med to forskellige steder.

1. **Hentning (web + mobil, identisk select-streng):** for personens medlems-id'er (samme id-mængde som
   `public_person_facts`):
   - `fact.select('id,sted_id,place:sted_id(navn,type)').eq('subjekt_type','person').in('subjekt_id', ids).not('sted_id','is',null)`
     (FK `fact.sted_id → place(id)` findes, schema.sql:3779). Indeks `ix_fact_subjekt` dækker; samme forespørgselsform
     kører allerede som anon i `fetchProveniens` (web/src/data/public.ts:270).
   - Detaljen hentes med den eksisterende `hentGeoDetaljer` (web- og mobil-`geoDatoer.ts`, bidder à 200), ikke et nyt
     kald til `fact_steddetalje`.
   - Kører parallelt med `public_person_facts`: web i `fetchPersonDetail`, mobil med `Promise.all` i `personFakta.ts`
     (mobilen henter i dag i rækkefølge, :84-86).
   - **Tolerant:** enhver fejl giver `{}`, og linjerne står uden sted, aldrig med en fejlbesked. Forespørgslen bygges
     inde i en async/try-blok uden `orThrow`, så også en synkron fejl (fx en mock uden `.not`, public.fejl.test.ts:15)
     bliver til `{}` og aldrig afviser hele `Promise.all`. Web-cachen (`personDetaljeCache`) kan derfor gemme et tomt kort
     i 5 min; det er accepteret.
   - Koden tåler rækker uden `place` eller `sted_id` (eksisterende e2e-mocks svarer sådan).
   - `stedForFakta` sendes ind via `faktaInput`: web `public.ts` (:523-530), mobil `byggFaktaInput` i `personFakta.ts`
     (:62-74, ny parameter). `personVisning.tsx` og `personUdgave.ts` spreder `...faktaInput` og ændres ikke.
2. **Kerne (`packages/core`):**
   - Ny ren funktion `stedForFaktaFraRaekker(raekker, detaljer)` omsætter rækkerne til
     `Record<factId, { stedId: number; navn: string; detalje: string | null }>`. **V1:** springer rækker over, hvor
     `place.type === 'relativ_henvisning'` eller navnet er tomt efter trim; tåler manglende `place`/`sted_id`.
   - `UdgaveFaktaInput` får valgfri `stedForFakta`. `UdgaveFaktaLinje` får valgfri `sted?: string`. Uden
     `stedForFakta` er output uændret.
   - **Etiket og detalje (M1):** for samme `stedId` bruges detaljen kun, når alle de relevante fakta med det `stedId` har
     samme detalje; ellers kun navnet. Etiket = `stedEtiket({ navn, detalje })` (samme som Livsrejse). For V2 er »de
     relevante« linjens kandidater; for V3 er det alle fakta i `input.rows` med samme faktatype og `stedId`.
   - **V3, stedet som værdi (I1, I3):**
     - Sted: i `faktaRaa` i grenen ved editionFacts.ts:498 (der er en valgt påstand, og alle påstande for faktummet er
       tomme). Faktummet får `vaerdi = etiket` og flaget `stedSomVaerdi: true`.
     - Betingelse (I1): faktummet har et gyldigt sted (V1), **og ingen** række i `input.rows` (alle medlems-id'er og
       udgaver) har en ikke-tom værdi for samme faktatype. Ellers er alt som i dag (ingen linje), så der ikke opstår en
       ekstra linje »Slesvig Domkirke« ved siden af »3. maj 1700 · Slesvig Domkirke«, og ingen falsk »skriver«-note.
     - Erstatningen sker før grupperingen, så samme etiket i to udgaver bliver én linje med ✓ som andre værdier.
       Forskellige steder i to udgaver giver det samme som to forskellige værdier i dag (»Kun i …«/»skriver«); det er en
       ægte uenighed om stedet og må gerne ses (M6).
     - Flaggede fakta springes over i `referencer` (:530-541), så en død med kun sted aldrig bliver reference.
     - Flaggede fakta på en markeret post droppes i `udenDaekkedeOmtaler` (`return []` ved :358), så de aldrig bliver en
       ny dæmpet note.
     - Grenen uden valgt påstand (:473-476) røres ikke.
     - `udgaverMedFakta` (:675-678): en udgave, hvis eneste fakta er stedfakta, får en chip. Det er ønsket: udgaven
       oplyser noget, læseren nu kan se.
     - En linje med stedet som værdi får ikke også `sted`.
   - **V2, `sted` på en almindelig linje (I2):**
     - Den interne `Linje` får `egneIder` (kun ikke-markerede fakta; sat ved :603/:615 og fjernet i `offentlig` :655).
       `Pulje`-poster (:668-669) får `factId`.
     - `sted` sættes efter noteløkken i `byggUdgaveFakta` (:703-708), ikke i `linjerFor`.
     - Kandidater = `egneIder` plus »fakta der giver ✓«: de puljeposter x med `ens(l, x)`, hvor linjen fik en
       `enig`-note (enkeltværdi: hele puljen; flerværdi: kun de parrede). Uden valgt udgave bruges kun `egneIder`.
     - Et markeret faktum (også `fejl: true`) er aldrig kandidat.
     - `sted` sættes kun, når kandidaterne med sted har præcis ét forskelligt `stedId`; ellers udelades det.
   - **Ingen gentagelse:** sammenlign uden forskel på store og små bogstaver (en lille indpakning om `staarITeksten`;
     selve `staarITeksten` ændres ikke). Står navnet i værdien, udelades stedet. Står kun detaljen i værdien, vises kun
     navnet. Stavevarianter (»Kbhvn.« mod »København«) fanges ikke og giver fx »i Kbhvn. · København«; det accepteres
     (mere oplysning, aldrig forkert) og låses med en test.
   - **Aldrig `sted`** på `daempet`-linjer, på linjer med `vaerdi === ''` (M2) og på påskrifterne »Kun i …«, »skriver«
     og `ogsaaSom`. (En »Kun i …«-påskrift kan godt have stedet som sin værdi efter V3; det er ikke det samme som `sted`.)
3. **Visning (M7):** `linje.sted` står inline efter værdien med » · « som skilletegn: web et `<span>` i `DAEMPET`-stil
   (PersonFakta.tsx:66; værdien vises ved :133-135), mobil en indlejret `<Body size={12} color={Colors.inkMuted}>` i
   værdiens `<Body>` (`[id].tsx:498-499`). Ingen ændring af kort eller Livsrejse.
4. **Paritet (V4):** `fact`, `place` og `fact_steddetalje` står allerede som `B` i `paritet.test.ts`, så den fanger intet
   nyt. Tilføj en blok som :166-184, der kræver den samme select-streng i `web/src/data/public.ts` og
   `mobile/src/data/personFakta.ts`.

## Ikke med

- Steder på familiefakta (vielse/skilsmisse i familieblokken) — eget punkt, hvis ønsket.
- Redigering af sted (#583), kort og Livsrejse.
- De 23 tomme fakta, hvor en anden udgave har en værdi af samme type: de forbliver skjulte som i dag (8 af dem nævner et
  andet sted end den daterede udgave; uenigheden vises ikke, hverken før eller efter).

## Test / færdigbevis

- Kerne:
  - linje får sted; detalje i parentes; samme `stedId` med forskellig detalje giver kun navnet (M1);
  - gentagelse udeladt, også ved forskel i store og små bogstaver; kun detaljen i teksten giver kun navnet;
    stavevariant giver »i Kbhvn. · København«;
  - relativt sted og tomt navn giver intet sted (V1);
  - to forskellige steder blandt kandidaterne giver intet sted; markeret faktum (også `fejl: true`) bidrager ikke;
    ✓-udgave med andet sted giver intet sted; uden valgt udgave kun egne id'er (V2);
  - V3: faktum uden værdi med sted giver en linje med stedet som værdi; samme sted i to udgaver giver én linje med ✓;
    uden gyldigt sted ingen linje; har en anden medlemsrække en værdi af samme type, ingen ny linje: uden valgt udgave én
    linje, valgt 1939 (dateret) ingen »skriver«, valgt 2018-20 (tom) som i dag; to forskellige steder i to udgaver giver
    »Kun i …« med stedet som værdi (M6);
  - V3-flag: ingen reference af en død med kun sted; markeret post giver ingen ny dæmpet note; ny chip for en udgave med
    kun stedfakta;
  - aldrig `sted` ved `daempet`, `vaerdi === ''`, »Kun i …«, »skriver«, `ogsaaSom`;
  - ingen `stedForFakta` giver uændret output (alle eksisterende tests grønne);
  - `stedForFaktaFraRaekker`: manglende `place`/`sted_id` tåles.
- Web og mobil: hentning (mock-svar, fejl → `{}`, også synkron fejl), rendering af » · sted«; paritetsblokken (V4).
  Opdatér mocks: web public.fejl.test.ts (ingen `.not`) skal stadig være grøn; mobilens `fakeSb` (personFakta.test.ts:56)
  skal svare på `fact` og `fact_steddetalje` (M4).
- e2e lokalt (M5): udvid steder-detalje.spec.ts (svarer allerede `sted_id=not.is.null` uden `place`) med en
  `public_person_facts`-række, et `fact`-svar med `place:{navn,type}` og `fact_steddetalje`; påstå »· Testrup Kirke
  (koret)« i faktumlinjen og udeladt gentagelse. Eksisterende specs grønne.
- Manuel stikprøve i preview mod prod-data (læsning).
- Anon: ingen ny grant; RLS uændret — en levende persons fakta giver ingen række (eksisterende politik).
- Eksempeldata i tests er opdigtede (repoet er offentligt).

## Plan (én PR, Sonnet implementerer, Opus slutkontrol)

1. Kerne (TDD): `stedForFaktaFraRaekker`; typer; V3 i `faktaRaa` + flaget i `referencer`/`udenDaekkedeOmtaler`; V2 med
   `egneIder`/`factId` og `sted` efter noteløkken; M1-detaljereglen; gentagelsesreglen. Commit.
2. Web: hentning i `fetchPersonDetail` (`web/src/data/public.ts`) parallelt med fakta-RPC'en, detaljer via
   `hentGeoDetaljer`; `stedForFakta` i `faktaInput` (:523-530); vis i `PersonFakta.tsx`; tests inkl. public.fejl.test.ts;
   e2e. Commit.
3. Mobil: samme hentning med `Promise.all` i `mobile/src/data/personFakta.ts`; `byggFaktaInput` får `stedForFakta`;
   vis i `[id].tsx`; opdatér `fakeSb`. Commit.
4. Paritetsblok (V4), alle suiter (core, web, mobil + `tsc --noEmit`), web build, e2e. PR: »mobil: følger med her« og
   e2e-resultatet.
