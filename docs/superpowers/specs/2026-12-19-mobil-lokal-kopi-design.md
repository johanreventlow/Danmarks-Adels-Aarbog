# Mobilappen starter fra en lokal kopi af gæstedata — design

Dato: 2026-12-19 · Status: til projektejerens godkendelse (builder-check gennemført) · Rammer ikke prod (ingen DB-ændring, ingen web-ændring)

## Hvorfor

Mobilappen henter i dag hele databasen ved hver start (20-30 kald side for side i `mobile/src/data/load.ts`'s
`loadFromSupabase`) og bygger forsiden på telefonen; biografierne kommer ~10 s senere i prod, og forsiden venter på
dem op til en frist. Intet gemmes mellem starter, ud over login, bogmærker og sete kort. Projektejeren (PE) oplever
starten som langsom og ønsker (19/12):

- at appen viser resultater **fra sidst** med det samme, gerne blandet på en ny måde på forsiden,
- og henter opdaterede data **mere skjult** i baggrunden.

Målet er, at appen føles hurtig fra anden start og frem. Første start nogensinde (og efter en kassation af kopien) er
uændret.

## Mål, ikke-mål, anti-mål

**Mål**
- Fra anden start: forside, stamtræer, søgning og personsider kan bruges, så snart kopien er læst fra telefonen.
- Den friske hentning kører i baggrunden og lægges ind uden at nulstille forsiden eller træet under læserens finger.
- Gælder både gæster/læsere (de fleste i drift, PE 19/12) og redaktører (PE selv nu).

**Ikke-mål**
- At gøre første hentning hurtigere eller få den til at bære flere slægter — det er #622 punkt 1 (hver side henter kun
  sine egne data). Kopien er et supplement, ikke en erstatning.
- Offline-brug som funktion. Kopien kan bruges, når nettet svigter (se »Fejl«), men appen lover ikke offline.
- Web. Browseren har forside-filen og personsidernes cache (#607); dette er kun mobil.
- Redaktionens model (`redaktionModel`) — den hentes som i dag og gemmes aldrig.

**Anti-mål (gør det til en fiasko, selv hvis det virker)**
- **En levende, privat, staged eller skjult person ligger i kopien** (invariant 8). Det er det ene, der ikke må ske.
- Læseren ser gamle data uden at vide det, når den friske hentning fejler (erfaringen fra `mobil-tavs-seed-fallback`:
  appen faldt tavst til 5 eksempelpersoner).
- Forsiden eller træet hopper, når de friske data lander.

## Den bærende regel: kopien er altid gæstens udsnit

PE besluttede 19/12: **kun afdøde gemmes på telefonen**, og levende personer dukker først op, når den friske hentning er
færdig — også for redaktøren.

Databasens synlighedsregel er bredere end »afdød«: `public.person_offentlig` (`db-rls.sql`) skjuler levende, private og
staged personer, en afdød persons alias, når samme person er levende/privat i en anden udgave (#415), og
`family_offentlig` skjuler **hele familier** med blot ét ikke-offentligt medlem — med fakta, relationer og narrativer
via `entitet_offentlig`. Den regel kan appen ikke efterligne pålideligt. Derfor:

1. **Kopien laves kun af en indlæsning, der kørte på en sessionsløs klient** (anon-nøglen, `persistSession: false`,
   ingen gemt session) — samme udsnit, som en gæst får. Databasens RLS sorterer; appen gør ikke. Det afgøres af
   *klienten*, ikke af, om der tilfældigvis var en session: den delte klient i `mobile/src/lib/supabase.ts` genindlæser
   en gemt session fra AsyncStorage og kan få en session midt i en hentning, så en indlæsning på den kan aldrig skrive
   kopien.
   - Gæst: når appen ved start ved, at der ingen session er, kører den almindelige indlæsning på den sessionsløse klient
     → kopien laves af den uden ekstra hentning. Logger brugeren ind undervejs, starter `saetAuth` som i dag en ny
     indlæsning; den sessionsløse indlæsnings resultat er stadig gæstedata og må gerne gemmes.
   - Logget ind (redaktør eller kommende medlem): den almindelige indlæsning bærer sessionen og kan rumme levende
     personer → den bruges **aldrig** til kopien. I stedet laver appen en ekstra anon-indlæsning i baggrunden, **højst
     én gang i døgnet** (PE 19/12), og først når appens egen hentning er færdig. Det holder også den dag, medlemmer med
     samtykke får adgang til levende (skitsen i `db-rls.sql` §FREMTID).
2. **Fail-closed-tjek før skrivning:** står der i de *rå* personrækker fra den sessionsløse indlæsning én person med
   `levende` forskellig fra `false` (også `null`/manglende) eller `privat === true`, skrives kopien **ikke** (og en
   eksisterende kopi slettes), og der logges en advarsel. Tjekket kører på de rå rækker, fordi `mapAppPersons`
   (`load.ts`) laver `null` om til `false`. Tjekket er en ekstra sikring oven på RLS (som kræver `levende = false`),
   ikke filteret.

Konsekvens: redaktøren ser ved start gæstens udsnit (ingen levende, ingen staged, publicerede biografier), og den
friske, sessionsbårne hentning lægger resten til bagefter.

## Indhold og opbevaring

**Hvad gemmes:** de serialiserbare dele af det, `loadFromSupabase` returnerer — `db`, `aux`, `udgaveLag`,
`canonicalIdById`, `mergedFrom`, `rootId`, `focusId`, `relAId`, `relBId`, `genCoordsByPerson`, `parentsUnknownByPerson`,
`livsdatoBy`, `haendelserBy`, `storieBy`, `feedPins` — plus biografierne (`bioBy` fra `loadBios`) og geo, hvis den er
hentet. Ikke closures (`loadGeo`, `loadBios`). Medier gemmes som stier (`storage_path` osv.), aldrig som signerede
adresser; billederne signeres ved visning som i dag (`mobile/src/lib/feedMedia.ts`), så de kræver net.

**Hvornår:** først når biografierne er afgjort som `komplet`. En `delvis` eller fejlet bio-hentning overskriver aldrig
en eksisterende, komplet kopi.

**Hvor:** én fil i appens cache-mappe via `expo-file-system` (allerede en afhængighed). Ikke AsyncStorage: kopien er
formentlig flere MB, og AsyncStorage har række- og totalgrænser på Android. Skrives atomisk (ny fil, så omdøb), så en
afbrudt skrivning ikke efterlader en halv kopi. OS'et må gerne rydde cache-mappen — så er næste start blot langsom.

**Kopiens hoved:** formatversion, tidspunkt, antal personer. Kopien kasseres ved start, hvis
- formatversionen ikke passer (modellens form ændrer sig ofte; versionen tælles op, når det gemte ændrer form),
- den er ældre end **30 dage** (se »Mine valg«),
- filen ikke kan læses eller tolkes.

**Log-ud og brugerskift:** kopien slettes ikke, fordi den kun rummer gæstens udsnit (se »Mine valg«).

## Startforløbet

1. `load()` starter den friske hentning som i dag og læser samtidig kopien.
2. **Kopien er klar først:** modellen bygges af kopien (`buildModel` + udgavelag, som i dag), biografierne stemples ind,
   og staten sættes med `status: 'ready'`, `source: 'cache'`, `biosStatus: 'komplet'`. Forsiden blander med et nyt
   tilfældigt udgangspunkt (som i dag ved hver start) og `seenCards`-vægtene, så den ser ny ud. Træerne starter fra det
   gemte fokus som i dag (`startTraeer`), begrænset til personer i kopien.
3. **Den friske hentning lander (stille overgang):**
   - Modellen, aux, udgavelag osv. udskiftes, **men `loadEpoch` tælles ikke op** — forsiden genoptager sin strøm efter de
     viste kort i stedet for at starte forfra, som når biografierne stemples ind i dag.
   - Indtil de friske biografier er hentet, stemples kopiens biografier på de personer, der stadig findes; så hopper
     forsidens kort ikke tilbage til »uden tekst«. De friske biografier overskriver, når de kommer.
   - **`biosStatus` bliver `'komplet'`** under overgangen; de friske biografier er en stille opgradering. Forsiden i
     `index.tsx` fryser ellers (`alleAfgjort` falsk → ingen genoptagelse) i ~10 s. Fristen (`BIOS_FRIST_MS`) og
     bio-fejlvejen må ikke sætte `'fejl'` oven på kopiens biografier; en fejlet frisk bio-hentning efterlader kopiens.
     Personer uden bio i kopien (fx levende for redaktøren) får deres, når de friske kommer.
   - **Tilbagekaldelse:** kort på forsiden, fokus i træerne og åbne personsider, hvis person ikke findes i den friske
     model, fjernes/falder tilbage (fokus → stamfader som i `startTraeer`). Det er tilfældet, hvor en person er blevet
     skjult siden sidst.
   - Træernes fokus og valg bevares ellers.
4. **Kopien skrives** (gæst: af denne hentning; logget ind: af en senere anon-indlæsning, højst én gang i døgnet), når
   biografierne er `komplet`.
5. Hentes den friske indlæsning før kopien er læst (eller findes der ingen kopi), forløber alt som i dag.

Generationsvagterne (`loadGeneration`, `geoGeneration`, review 37 M5) gælder også kopien: en kopi, der læses færdig
efter et identitetsskift eller efter den friske hentning, kasseres.

**Identitet:** en model bygget af kopien er gæstedata og dermed identitetsneutral. River `saetAuth` den ned ved et
identitetsskift (log-ind/log-ud under visningen), starter den nye `load()` forfra og viser kopien igen straks; det er
accepteret.

**`source: 'cache'` i forhold til eksisterende tjek:** kopiens id'er er rigtige id'er, så `'cache'` behandles som
`'live'` i tjek, der spørger »er det eksempeldata?« (fx `selectDitTilManglerOffline`). Men appen **gemmer ikke fokus,
»mig« eller andre valg på enheden, mens `source === 'cache'`**: findes det gemte fokus eller »mig« ikke i kopien (fx
redaktøren selv, som er levende), ville et tilbagefald til stamfaderen ellers overskrive det gemte valg.

**Dit stamtræ, når det gemte fokus eller »mig« ikke er i kopien (PE 19/12, valg 1a):** Dit stamtræ viser »Henter dit
træ …« i stedet for et træ, indtil den friske hentning er landet; så starter det ved det gemte fokus/»mig« som i dag.
Resten af appen (forside, Slægtens stamtræ, søgning, personsider) virker straks. Fravalgt: at vise træet ved nærmeste
afdøde ane eller ved stamfaderen og flytte bagefter — træet ville hoppe, og læseren ville først se et forkert træ.
Findes det gemte fokus i kopien, eller er intet gemt, starter Dit stamtræ fra kopien som andre flader.

**Kortet:** den byggede `geo` gemmes i kopien, når den er hentet (den bygges af samme sessionsløse indlæsning). Er der
ingen geo i kopien, venter kortet på den friske hentning som i dag (`stashedLoadGeo` sættes først af den).

## Fejl skal kunne ses

Rækkefølgen ved fejl bliver **frisk → kopi → eksempeldata (5 personer)**.

- Fejler den friske hentning (efter det eksisterende genforsøg), mens kopien vises: appen bliver på kopien med
  `source: 'cache'` og et synligt banner med kopiens dato og »Prøv igen« (samme mønster som offline-banneret i dag).
- Fejler den friske hentning, og der er ingen brugbar kopi: eksempeldata som i dag.
- En fejlet anon-indlæsning til redaktørens kopi er tavs for brugeren (appen kører jo på den friske, sessionsbårne
  hentning), men logges; næste forsøg tidligst ved næste start.

## Afgrænsning af risiko

- **Ingen DB-ændring, ingen nye RPC'er, ingen nye grants.** Redaktørens ekstra anon-indlæsning er den samme, som enhver
  gæst laver i dag, højst én gang i døgnet pr. redaktør.
- **Mobilen er kun til udvikling** (kun PE's telefon); intet rammer prod-brugere.
- **Persondata på enheden:** kopien rummer kun det, enhver gæst kan hente fra databasen. Det noteres som beslutning i
  `docs/decisions.md` og som note på #622.

## Test (byggeren vælger form; disse skal være dækket)

- **Lækagetest (vigtigst):** syntetiske, opdigtede data, hvor en levende og en privat person optræder i hver gemt del
  (`db.persons`, ægteskaber inkl. fritekstnavnet `p2_name`, `aux`, livsdatoer, hændelser, historier, pins, bios). Tjekket
  skal nægte at skrive; søg i den serialiserede fil efter både id'er og navne.
- Kun anon-indlæsninger kan føre til skrivning (en indlæsning med session kan ikke).
- Kassation ved forkert version, for gammel kopi, ødelagt fil.
- Stille overgang: `loadEpoch` uændret, viste kort bevares, forsvundne personer fjernes fra forside og fokus;
  `biosStatus` forbliver `'komplet'`, og fristen/fejlvejen sætter ikke `'fejl'` oven på kopiens biografier.
- Intet fokus/»mig« skrives til enheden, mens `source === 'cache'`; Dit stamtræ viser »Henter dit træ …«, når det gemte
  fokus eller »mig« mangler i kopien.
- En indlæsning på den delte (sessionsbærende) klient kan aldrig skrive kopien; tjekket afviser `levende` = `null`.
- `delvis`/`fejl`-biografier overskriver ikke en komplet kopi.
- Fejlrækkefølgen frisk → kopi → eksempeldata, og banneret ved `source: 'cache'`.
- Måling på PE's telefon: kopiens størrelse, læse- og byggetid ved start (Release-build), tid til første forsidekort
  før/efter.

## Fremgangsmåder, der blev overvejet

- **A. Gem sidste sessions data og start fra dem** — *valgt (PE 19/12)*. Hele appen bliver hurtig, bygger på den vej,
  appen allerede har for lokale data (eksempeldata i `seed.ts` har samme form).
- **B. Gem kun forsidens kort.** Mindst arbejde, men kun forsiden bliver hurtig; stamtræ og personsider venter som i dag.
- **C. Brug webbens forside-fil (`/api/forside-data`) og gem den lokalt.** Hurtig forside også første gang, men gør
  mobilen afhængig af webbens server, kræver oversættelse af formatet, og resten af appen er stadig langsom.

Inden for A blev **at filtrere redaktørens egen model på telefonen** fravalgt: databasens synlighedsregel
(levende/privat/staged/alias/hele familier) kan ikke efterlignes pålideligt i appen.

## Mine valg (byggeren må ændre dem, PE bør se dem)

- **Udløb efter 30 dage** (*godkendt af PE 19/12*), ikke 7: kopien rummer kun gæstedata, og afdøde ændrer sig sjældent;
  7 dage ville tage gevinsten fra læsere, der åbner appen ugentligt. Tilbagekaldelser fanges af den friske hentning ved
  hver start; kun hvis den fejler i hele perioden, kan en siden skjult person stå på telefonen i op til 30 dage.
- **Ingen sletning ved log-ud**: kopien er gæstens udsnit, så log-ud ændrer ikke, hvad den må vise; sletning ville kun
  gøre næste start langsom. (PE godkendte 19/12 sletning ved log-ud, før det stod klart, at kopien altid er gæstedata.)
- **Redaktørens kopi højst én gang i døgnet**, startet når appens egen hentning og biografier er færdige.
- Fil i cache-mappen, ikke dokumentmappen.

## Overladt til byggeren

- Hvordan anon-indlæsningen får en klient uden session (fx en klient-parameter på `loadFromSupabase`, som
  `hentVaabenLag` allerede har) — uden at røre `mobile/src/lib/supabase.ts`'s sessionsklient.
- Serialiseringens form (JSON er nok; komprimering kun hvis målingen kræver det).
- Hvor koden bor (`mobile/src/data/…`); den er mobil-specifik, så ikke `packages/core`, medmindre web får brug for den.
- Om geo hentes til kopien med det samme (i den sessionsløse indlæsning) eller kun gemmes, når kortet har været åbnet.
- Banners ordlyd (kort, på dansk, med kopiens dato).
