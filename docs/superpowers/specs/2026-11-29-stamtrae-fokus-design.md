# Stamtræet: hvem står i fokus, og hvordan skifter man · design

Dato 29/11. Brainstorm med projektejeren efter telefontesten. Gælder mobil (Fokus, Kolonner, Spor) og web
(Fokus, Kolonner).

## Hvorfor

Projektejeren: stamtræet står »nogle gange bare på en person, jeg tidligere har set personprofil for eller på anden måde
har klikket på. Men der behøver ikke være sammenhæng til det, jeg tidligere har gjort, og det, jeg vil i stamtavlen.
Men det KAN der være.« Ønsket: »en forståelig måde at starte browsing i stamtræet på den person, man er interesseret i.
Det kan være med udgangspunkt i toppen, bunden eller med en interessant person, man vil vide mere om.«

I dag (kortlagt 29/11):
- Mobil: fokus (`focusId` i `mobile/src/store/useStore.ts`) huskes mellem faneskift; starter på et gæt (personen med
  forældre og flest børn, `mobile/src/data/load.ts:525-545`); flyttes af tryk i træet, linjechips og »Vis i stamtræ«
  på personsiden (`mobile/src/app/person/[id].tsx:397`). Ingen søgning i træet.
- Web: fokus følger URL'en (`personId ?? fokusId`, `web/src/Folgesvend.tsx:63`), så **at åbne en personside flytter
  stamtræets fokus**; skift til stamtræ-fanen tager den person med (`Folgesvend.tsx:423`). Start: samme gæt
  (`startFokus`).
- Et tryk betyder tre forskellige ting: Fokus skifter fokus, Kolonner vælger (drill), Spor åbner profilen på midterkortet.

## Mål

1. **»Start fra«-linje øverst i stamtræet** i alle visninger på begge platforme:
   `Viser: <navn>   Skift ▾`. Navnet er personen i fokus (Kolonner: den valgte).
2. **»Skift«** åbner et valg med, i denne rækkefølge:
   - Søgefelt (personer i den indlæste model, samme søgning som søgefanen/søgefeltet).
   - ▲ Slægtens stamfader (modellens rod, `rootId`).
   - ▲ Linjens stamfader — kun når en linje er valgt (mobilens linjechip; web har ingen linjechip og viser den ikke).
   - ★ Mig — kun når »mig« er sat.
   - Senest set: op til 5 personer.
   Et valg sætter fokus, nulstiller Kolonners drill, genbygger Spor og lukker valget.
3. **Senest set:** personer, man har haft i fokus i træet eller åbnet profilen for, nyeste først, uden gentagelser,
   højst 5. Gemmes kun lokalt på enheden (AsyncStorage / localStorage), som »mig«. Kanoniske id'er. Vises kun, hvis
   personen findes i den aktuelle model (så en levende person, man ikke længere må se, forsvinder af sig selv).
4. **Fokus flytter kun ved et aktivt valg:** »Skift«, »Vis i stamtræ« på personsiden, et tryk/stryg i træet, en
   linjechip. At åbne en personside flytter ikke stamtræets fokus.
   - Web: stamtræets fokus er sin egen tilstand (`/stamtrae?fokus=<id>` som i dag); `/person/<id>` rører den ikke, og
     skift til stamtræ-fanen åbner den sidste stamtræ-fokus, ikke personen fra personsiden. Personsiden får (eller
     beholder) en eksplicit »Vis i stamtræ«, der åbner `/stamtrae?fokus=<id>`.
5. **Start:** seneste stamtræ-fokus (gemt lokalt) → ellers mig → ellers slægtens stamfader. Gættet »flest børn« udgår.
   Web: et `fokus` i URL'en vinder altid (et link er et aktivt valg).
6. **Én regel for tryk:** første tryk gør personen til fokus; tryk på kortet, der allerede er i fokus, åbner profilen.
   »Åbn profil ›« bliver på kortet i fokus.
   - Mobil Fokus: kortet i fokus (søskendekortet med »I FOKUS«) åbner profilen ved tryk.
   - Mobil Kolonner: tryk = vælg (drill, som i dag); tryk på den valgte = åbn profil.
   - Spor: uændret (følger allerede reglen).
   - Web: klik = fokus (detaljepanelet følger fokus som i dag); klik på den, der er i fokus, åbner personsiden i stedet
     for at lukke panelet.
7. **Kolonner: ny midte.** Langt tryk på et kort gør personen til ny midte (anker), med et let haptisk dunk på mobil.
   Det valgte kort får en synlig knap »⌖ Gør til midte«. Web: kun knappen.

## Ikke-mål

- Spors ned-regel (særskilt: `2026-11-29-spor-linjen-design.md`).
- Langt tryk i Fokus og Spor.
- Synkronisering af »Senest set« mellem enheder eller til databasen.
- Deep links til mobilens stamtræ.
- Søgning på tværs af slægter.

## Anti-mål

- Fokus, der skifter, uden at man selv har valgt det.
- Skjulte gestus uden en synlig vej til det samme.
- Nye databasekald eller nye anon-grants (alt bygger på den indlæste model).

## Begrænsninger

- GDPR (invariant 8): »Senest set« er lokal og filtreres mod den aktuelle model; intet sendes nogen steder.
- PR'er: »mobil:«-linje; web-e2e lokalt før merge; paritetstesten må ikke se nye kald.
- Fælles logik (rækkefølge for »Senest set«, startreglen) i `packages/core`, så web og mobil ikke divergerer.

## Tilgange

| Tilgang | Fordel | Ulempe |
|---|---|---|
| **A · »Start fra«-linje med Skift (valgt)** | Viser altid, hvor man står; dækker top, bund og en bestemt person; husker stadig | Mobil skal have søgning i træet; web skal skille træ-fokus fra personsiden |
| B · Fast startpunkt ved hver åbning | Forudsigelig | Mister »fortsæt hvor jeg slap«; en bestemt person kræver omvej |
| C · Som i dag, men kun aktive valg flytter fokus | Mindst arbejde | Ingen forståelig måde at starte fra top/bund/person |

Projektejeren valgte A (29/11), godkendte tryk-reglen og bad om langt tryk i Kolonner.

## Afklaret efter gennemlæsning (builder-check 29/11)

- **»Mig« findes på begge platforme:** mobil `meId` (AsyncStorage `daa_me_id`, sættes på personsiden og i Konto), web
  `web/src/data/migLager.ts` (localStorage `daa_me_id`). Intet nyt »mig«-arbejde.
- **To lokale nøgler:** én for seneste stamtræ-fokus (ét id) og én for »Senest set« (liste, højst 5). *(min afgørelse)*
- **Fokus er fælles for visningerne** (mobil `focusId`, web URL'ens `fokus`). »Skift«, »Vis i stamtræ« og »Gør til
  midte« går gennem samme vej som `setFocus` i dag: fokus = personen, Kolonners anker = personen, drill nulstilles,
  Spor genbygges fra personen. Alle tre skriver til »Senest set« og til seneste stamtræ-fokus.
- **Web, URL:** `fokus` i URL'en vinder; uden parameter bruges seneste stamtræ-fokus, så mig, så slægtens stamfader.
  Historik som i dag (kortvalg push, sidelæns drift replace); ingen nye URL-parametre. *(min afgørelse)*
- **Startkæden falder igennem**, når et gemt id ikke findes i den aktuelle model (fx en levende person efter
  log-ud): seneste fokus → mig → `rootId` (første person uden forældre; findes altid, når modellen har personer).
  *(min afgørelse)*
- **Web-klikreglen** gælder kortene i stamtræet, ikke detaljepanelet, og er ens i smal og bred visning. *(min afgørelse)*
- **Haptik:** `expo-haptics` bruges allerede i `tree.tsx`; ingen ny afhængighed.

## Overladt til den, der bygger

- Visuelt udtryk for linjen og valget (genbrug mobilens `PersonPicker`-ark med `TastaturRamme`; web: eksisterende
  søgekomponent).
- Hvor »Senest set« registreres (ét sted pr. platform: hvor fokus sættes, og hvor personsiden åbnes).
