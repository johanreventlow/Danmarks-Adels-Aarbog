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

1. **Hentning (web + mobil, samme kald, i `@daa/core`-agtig form pr. app):** for personens medlems-id'er
   (samme id-mængde som `public_person_facts`):
   - `fact.select('id,sted_id,place:sted_id(navn)').eq('subjekt_type','person').in('subjekt_id', ids).not('sted_id','is',null)`
     (PostgREST-indlejring via FK `fact.sted_id → place`; fungerer indlejringen ikke, så `place.select('id,navn').in('id', stedIds)`).
   - `fact_steddetalje.select('fact_id,detalje').in('fact_id', factIds)` for de fundne fakta.
   - Kører parallelt med `public_person_facts` (siden venter ikke ekstra). **Tolerant:** enhver fejl giver `{}` — linjerne
     står uden sted, aldrig en fejlbesked. Bidder som de eksisterende (`chunks`) for store id-mængder.
2. **Kerne (`packages/core`):** `UdgaveFaktaInput` får valgfri `stedForFakta?: Record<factId, { navn: string; detalje:
   string | null }>`. `UdgaveFaktaLinje` får valgfri `sted?: string`, sat af `byggUdgaveFakta`:
   - linjens fakta-id'er (dem, `noegle` bygges af) → det første med et sted (i linjens rækkefølge);
   - tekst = `stedEtiket({ navn, detalje })` (»Slesvig Domkirke (koret)«), samme som Livsrejse;
   - **ingen gentagelse:** udelades, når `staarITeksten(linje.vaerdi, navn)` (fx »25. april 1861 på Pederstrup«);
   - udelades for `daempet`-linjer og linjer uden værdi (`vaerdi === ''`).
   - Ingen andre ændringer i linjebygningen (noter, »Kun i …«, sammenligning er uændrede: stedet er pr. faktum, ikke pr.
     påstand, og indgår aldrig i ✓/»skriver«).
3. **Visning:** web (`personVisning.tsx`/`PersonFakta.tsx`) og mobil (`mobile/src/app/person/[id].tsx`) viser
   `linje.sted` efter værdien med » · « som skilletegn, i samme dæmpede stil som datoens forbehold. Ingen ændring af kort
   eller Livsrejse.
4. **Paritet:** de nye kald står i begge apps; `packages/core/src/__tests__/paritet.test.ts` opdateres, så de dækkes.

## Ikke med

- Steder på familiefakta (vielse/skilsmisse i familieblokken) — eget punkt, hvis ønsket.
- Redigering af sted (#583), kort og Livsrejse.

## Test / færdigbevis

- Kerne: linje får sted; detalje i parentes; gentagelse udeladt; linje med to fakta-id'er tager det første med sted;
  daempet/tom linje uden sted; ingen `stedForFakta` → uændret output (alle eksisterende tests grønne).
- Web og mobil: hentning (mock-svar, fejl → `{}`), rendering af » · sted«; paritetstesten.
- e2e lokalt (web-PR) + manuel stikprøve i preview mod prod-data (læsning).
- Anon: ingen ny grant; RLS uændret — en levende persons fakta giver ingen række (eksisterende politik).

## Plan (én PR, Sonnet implementerer, Opus slutkontrol)

1. Kerne: type + `byggUdgaveFakta` + tests (TDD).
2. Web: hentning i `fetchPersonDetail` (`web/src/data/public.ts`) parallelt med fakta-RPC'en; send `stedForFakta` ind; vis.
3. Mobil: hentning i `mobile/src/data/personFakta.ts` (samme kald); send ind; vis i personskærmen.
4. Paritetstest, alle suiter, tsc, build, e2e.
