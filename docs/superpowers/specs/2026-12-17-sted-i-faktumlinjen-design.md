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

Revideret efter Opus-spec-review 17/12 (V1–V4 + mindre punkter) og projektejerens valg 17/12 om fakta uden værdi.

**Målt i prod 17/12 (læsning, afdøde personers fakta):** 1.538 personfakta har et sted. 104 af dem har sted, men
hverken dato eller tekst i den valgte påstand (96 begravelse, 5 død, 2 dåb, 1 fødsel) og får i dag ingen linje. 6 peger
på et sted af typen `relativ_henvisning`. 0 har tomt stednavn. 0 tilfælde af samme person, faktatype og værdi med to
forskellige steder.

1. **Hentning (web + mobil, identisk select-streng):** for personens medlems-id'er (samme id-mængde som
   `public_person_facts`):
   - `fact.select('id,sted_id,place:sted_id(navn,type)').eq('subjekt_type','person').in('subjekt_id', ids).not('sted_id','is',null)`
     (FK `fact.sted_id → place(id)` findes, schema.sql:3779; ingen reserveløsning nødvendig). Indeks `ix_fact_subjekt`
     dækker; samme forespørgselsform kører allerede som anon i `fetchProveniens` (web/src/data/public.ts:270).
   - Detaljen hentes med den eksisterende `hentGeoDetaljer` (web- og mobil-`geoDatoer.ts`, bidder à 200), ikke et nyt
     kald til `fact_steddetalje`.
   - Kører parallelt med `public_person_facts`: web i `fetchPersonDetail`, mobil med `Promise.all` i `personFakta.ts`
     (mobilen henter i dag i rækkefølge, :84-86). **Tolerant:** enhver fejl giver `{}`, og linjerne står uden sted, aldrig
     med en fejlbesked. Web-cachen (`personDetaljeCache`) kan derfor gemme et tomt kort i 5 min; det er accepteret.
   - Koden tåler rækker uden `place` eller `sted_id` (eksisterende e2e-mocks svarer sådan).
2. **Kerne (`packages/core`):**
   - Ny ren funktion `stedForFaktaFraRaekker(raekker, detaljer)` omsætter rækkerne til
     `Record<factId, { stedId: number; navn: string; detalje: string | null }>`. **V1:** springer rækker over, hvor
     `place.type === 'relativ_henvisning'` eller navnet er tomt efter trim.
   - `UdgaveFaktaInput` får valgfri `stedForFakta`. `UdgaveFaktaLinje` får valgfri `sted?: string`, sat inde i `linjerFor`
     (hvor id-kortet er lokalt) med betinget spread som `fornavne`. `noegle` læses ikke baglæns.
   - **V2, hvilket sted:** kandidater er linjens egne, ikke-markerede fakta (et markeret faktum, også med `fejl: true`,
     tæller aldrig) plus de fakta, der giver linjen »✓ også i X«. Sted vises kun, når kandidaterne med sted har præcis ét
     forskelligt `stedId`. Har de flere, udelades stedet (projektejerens valg kan senere blive »vis begge«).
   - **V3, fakta uden værdi (projektejerens valg 17/12: vis dem):** et faktum uden tekst og dato, men med et gyldigt sted,
     får stedet som værdi: `vaerdi = stedEtiket({ navn, detalje })`, fx »Begravelse: Slesvig Domkirke (koret)«. Det sker
     før grupperingen, så samme sted i to udgaver bliver én linje med ✓ som andre værdier. En sådan linje får ikke også
     `sted`. Uden gyldigt sted (relativt eller intet) er alt som i dag: ingen linje. Erstatningen gælder kun, når
     **ingen** påstandsrække for samme faktum (i nogen udgave) har en værdi. Har én udgave en dato, forbliver de tomme
     rækker tomme som i dag, så der ikke opstår en ekstra linje »Slesvig Domkirke« ved siden af »3. maj 1700 · Slesvig
     Domkirke«. Test begge tilfælde.
   - Tekst = `stedEtiket({ navn, detalje })`, samme som Livsrejse.
   - **Ingen gentagelse:** sammenlign uden forskel på store og små bogstaver (en lille indpakning om `staarITeksten`;
     selve `staarITeksten` ændres ikke). Står navnet i værdien, udelades stedet. Står kun detaljen i værdien, vises kun
     navnet. Stavevarianter (»Kbhvn.« mod »København«) fanges ikke og giver fx »i Kbhvn. · København«; det accepteres
     (mere oplysning, aldrig forkert) og låses med en test.
   - Aldrig sted på `daempet`-linjer eller på påskrifterne »Kun i …«, »skriver« og `ogsaaSom`.
3. **Visning:** web (`PersonFakta.tsx`, værdien vises ved :135) og mobil (`mobile/src/app/person/[id].tsx`, ved :499)
   viser `linje.sted` efter værdien med » · « som skilletegn. Stil: web `DAEMPET` (PersonFakta.tsx:66), mobil
   `Body size 12 Colors.inkMuted` (`[id].tsx:498`). Ingen ændring af kort eller Livsrejse.
4. **Paritet (V4):** `fact`, `place` og `fact_steddetalje` står allerede som `B` i `paritet.test.ts`, så den fanger intet
   nyt. Tilføj en blok som :166-184, der kræver den samme select-streng i `web/src/data/public.ts` og
   `mobile/src/data/personFakta.ts`.

## Ikke med

- Steder på familiefakta (vielse/skilsmisse i familieblokken) — eget punkt, hvis ønsket.
- Redigering af sted (#583), kort og Livsrejse.

## Test / færdigbevis

- Kerne:
  - linje får sted; detalje i parentes;
  - gentagelse udeladt, også ved forskel i store og små bogstaver; kun detaljen i teksten giver kun navnet;
    stavevariant giver »i Kbhvn. · København«;
  - relativt sted og tomt navn giver intet sted (V1);
  - to forskellige steder på samme linje giver intet sted; markeret faktum (også `fejl: true`) bidrager ikke; ✓-udgave
    med andet sted giver intet sted (V2);
  - faktum uden værdi men med sted giver en linje med stedet som værdi; samme sted i to udgaver giver én linje med ✓;
    uden gyldigt sted ingen linje (V3);
  - `daempet`, »Kun i …«, »skriver«, `ogsaaSom` uden sted;
  - ingen `stedForFakta` giver uændret output (alle eksisterende tests grønne);
  - `stedForFaktaFraRaekker`: manglende `place`/`sted_id` tåles.
- Web og mobil: hentning (mock-svar, fejl → `{}`), rendering af » · sted«; paritetsblokken (V4).
- e2e lokalt: »· Testrup Kirke (koret)« i faktumlinjen og udeladt gentagelse; eksisterende mocks grønne.
- Manuel stikprøve i preview mod prod-data (læsning).
- Anon: ingen ny grant; RLS uændret — en levende persons fakta giver ingen række (eksisterende politik).
- Eksempeldata i tests er opdigtede (repoet er offentligt).

## Plan (én PR, Sonnet implementerer, Opus slutkontrol)

1. Kerne: `stedForFaktaFraRaekker`, typer, `linjerFor`/`byggUdgaveFakta` (V1–V3) + tests (TDD).
2. Web: hentning i `fetchPersonDetail` (`web/src/data/public.ts`) parallelt med fakta-RPC'en, detaljer via
   `hentGeoDetaljer`; send `stedForFakta` ind (`personVisning.tsx`); vis i `PersonFakta.tsx`; e2e.
3. Mobil: samme hentning med `Promise.all` i `mobile/src/data/personFakta.ts`; send ind (`personUdgave.ts`); vis.
4. Paritetsblok (V4), alle suiter, tsc, build, e2e. PR: »mobil: følger med her« og e2e-resultatet.
