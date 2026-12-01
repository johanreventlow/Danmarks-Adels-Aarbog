# 7b: Er DB-læselag, web og mobil klar til flere slægter? (read-only forundersøgelse)

Kode: worktree docs-7b-ny-slaegt (main 7bf96200). Prod: kun SELECT. Stier er relative til worktree'en.

## Kort konklusion

- **DB-læselaget er klart.** Ingen public-funktion eller -view har `slaegt_id=1`, `source_id=1/3` eller kode-literaler. De data-bærende dele (`lineage.slaegt_id`, `lineage_scheme.slaegt_id`, `lineageContextKey = slaegt:X:lineage:Y:scheme:Z`) er allerede slægtsbevidste.
- **Web og mobil er ikke klar.** Appen behandler ÉN model som ÉN slægt. `/slaegt/<slug>` er kun en URL-skal. Modellen, linjelisten, personantal, stamtræets startpunkter, personsidens slægtsetiket, »Om slægten« og slægtsnavnet i statuslinjen er globale, og slægtsnavnet er altid Reventlow.
- Kode-kollisionen VI er i sig selv **ikke** et problem i nøglelaget (alt nøgles på (source, kode) eller lineage-id). Den er et visningsproblem, og dér er den præfiks-logik, der skulle afhjælpe den, død kode (se 2.4).

---

## 1. Hårdkodning

### 1a. Produktionskode (skal ændres, eller er bevidst valg)

| Sted | Hvad | Konsekvens med slægt 2/3 |
|---|---|---|
| `web/src/data/nav.ts:38-51` | `SLAEGTER` er en konstant med én post (`slug:'reventlow'`), `STANDARD_SLAEGT='reventlow'`. `slaegt`-tabellen læses ikke af nogen klient (grep: ingen `from('slaegt')`). | Nye slægte findes ikke i menu, register eller URL: `parseFolgesvendPath` (nav.ts:~108) giver `ukendtSlaegt` for ukendt slug. Skal udvides: enten ny konstant (slug, navn, våben) eller læs `slaegt`. Anon har SELECT på `slaegt`. |
| `web/src/components/PersonSide.tsx:111-113` | `slaegt = v.linjer.length ? findSlaegt(STANDARD_SLAEGT) : null`. Kommentaren siger selv »i dag kun Reventlow«. | En Walstorp-person får etiketten »Reventlow · VI. …«, slægtskortet »Slægten Reventlow« (l. 387-393) og brødkrumme til Reventlow (l. 180). Også `stamtraePath(slaegt?.slug ?? STANDARD_SLAEGT, …)` l. 153. Slægten skal udledes af personens linjers `slaegt_id`. |
| `web/src/data/model.ts:174`, `mobile/src/data/load.ts:548` | `slaegtsnavn: slaegtsrodensNavn(lineageRows)` | Se 4: giver altid laveste rod-id = »Reventlow«. |
| `packages/core/src/slaegtsrod.ts:35-39` (`findSlaegtsrod`) | Vælger kandidaten med lavest id blandt ALLE rødder. | Samme. Funktionen er bevidst bagudkompatibel (»pegede hårdt på lineage 1«). |
| `web/src/data/public.ts:478-479` + `packages/core/src/omSlaegten.ts:38-44` + `mobile/src/data/about.ts:19-20` | `fetchAbout` henter ALLE `slaegt`/`lineage`-narrativer og ALLE lineage-rækker; `byggAboutSections` tager `.find(key.startsWith('slaegt:'))` (første slægts-narrativ, uanset hvilken) og lister alle linjer. | Slægtens forside viser forkert »Generelt«-indledning og alle slægters linjeafsnit. |
| `web/src/data/presensLinjer.ts:73-76`, `mobile/src/data/presensLinjer.ts:115`, `web/src/data/redaktionRead.ts:325` (`SLAEGT_SUBJEKT_ID = 1`), `mobile/src/data/redaktionRead.ts:333` | `narrative` med `subjekt_type='slaegt', subjekt_id=1` er sentinel for »hele slægten«. Kommentaren siger det er en sentinel, ikke FK. | Det er tilfældigvis også slægt 1. Redaktøren (`web/src/Redaktion.tsx:775-780`, `mobile/.../slaegt.tsx:24`) kan kun skrive ÉT »Generelt« (id 1). Walstorps og Muggeles egne indledninger kan ikke oprettes i redaktionen uden ændring. Læsersiden (`fetchAbout`) skiller ikke mellem dem alligevel. |
| `web/src/components/primitives.tsx:21` | Kicker »Slægten Reventlow« | Literal. |
| `web/src/components/PresensView.tsx:367,373` | »Reventlow / Præsensliste«, »Slægten Reventlow« | Præsenslisten er Reventlow-specifik (`presens_kode` er globalt unik: `lineage_presens_kode_uidx`). Slaegtsbjaelke viser den for redaktionen under ALLE slugs (`web/src/Folgesvend.tsx:704`, `visPraesens={session?.role === 'redaktion'}`). |
| `web/src/Redaktion.tsx:1152` | Literal »Reventlow« i redaktionens topbjælke | |
| `mobile/src/app/about.tsx:16`, `mobile/src/app/(tabs)/index.tsx:31` (`const SLAEGT = 'Reventlow'`), `mobile/src/components/HomeTopBar.tsx:50`, `mobile/src/components/MenuDrawer.tsx:67`, `mobile/src/app/praesens.tsx:413` | Literal »Reventlow« | Mobilen har ingen slægtsvælger i drift. |
| `mobile/src/components/SlaegtPicker.tsx:19-25` | Hårdkodet liste: Reventlow aktiv, Bardenfleth/Ahlefeldt-Laurvig/Scheel »ikke tilføjet« (ikke klikbare; `onPress={onClose}` for alle). | Skal erstattes af reel liste. Mobil er dev-only (memory), så lav prioritet. |
| `mobile/src/data/seed.ts` | Reventlow-offline-seed | Fallback; irrelevant for Walstorp. |
| `web/src/data/presens.ts`, `web/src/data/presensLinjer.ts` | Kommentarer/eksempler med Reventlow; selve koden er generisk. | Kun kommentarer. |

Intet fundet i `packages/*/src` af typen `slaegt_id === 1`, `source_id === 1/3`, linjekode-literaler `'I'..'VI'` eller lineage-id-literaler (grep'et med mange mønstre; kun kommentarer og eksempler nævner Reventlow). `packages/feed` har ingen slægtsantagelser (kort-slaegt = »slægtskabskort« mellem to personer, ikke slægt).

### 1b. Tests (ikke produktion)
Kun nævnt for fuldstændighed: `__tests__`-mapper i `packages/core`, `web`, `mobile` bruger Reventlow-fixtures. De er undtaget fra grep (`--exclude-dir=__tests__`). Ikke gennemgået enkeltvis.

### 1c. SQL (`schema.sql`, `db-migrations.sql`, `db-rls.sql`, `db-verify.sql`)
- Ingen `public_*`-funktion eller view bruger `slaegt_id = 1`, `source_id = 1/3` eller linjekoder. Prod-tjek (se 5) bekræfter, at de eneste public-funktioner, der nævner `slaegt|lineage`, er `public_person_source_coordinates` (generisk), `lineage_*`-hjælpere, `entitet_offentlig`, `slaegtsnavn_*`.
- `source_id=3` forekommer kun i **1939-genimportens skrivestier** (`db-migrations.sql:8096-8229, 8717-8748, 11861, 12741-12751, 12930`; `schema.sql:6226`): `red_*`/reimport-writere hårdkodet til 1939 v50. Rører ikke læselaget; frosset.
- `db-migrations.sql:3945`: `v_slaegt TEXT := 'Reventlow'` er den historiske backfill (rod-oprettelse), engangs.
- `db-verify.sql:8439` bruger `WHERE kode='I' LIMIT 1` og `:8487,8496` Reventlow-eksempler: kun tests; kode I er kun source 1 slægt 1, og påvirkes ikke af VI/VII/VIII.

---

## 2. Slægtsbevidste komponenter

Fælles mønster: komponenterne får et `Slaegt`-objekt (slug, navn, våben) fra den hårdkodede `SLAEGTER`, men **modellen filtreres aldrig på slægt**.

1. **`SlaegterMenu.tsx`**: generisk, A-Å, søg og »senest besøgt« (localStorage `daa_senest_slaegt`, `Folgesvend.tsx:288,456`). Virker med flere slægter, så snart `SLAEGTER` har dem. Bogstavgruppering bruger `s.navn[0]`, så »von Walstorp« (hvis navnet gemmes sådan) havner under V; bør afklares om sorteringsnavn (`slaegt.sorteringsnavn` findes i skemaet, `schema.sql:2147-2156`, men læses ikke) skal bruges.
2. **`SlaegtsMaerke.tsx`**: falder tilbage til monogram, hvis `vaaben.maerke` mangler; virker uden våben. Monogram = `navn[0]` (»v« for von Walstorp).
3. **`Slaegtsbjaelke.tsx`**: generisk på `slaegt.slug`. Præsens-fanen vises for redaktionen under alle slugs (se 1a). Sider som Stamtræ, Besiddelser, Våben peger alle på globale data.
4. **`SlaegtskabsLinje.tsx`**: ren visning af `SlaegtskabsKontekst` (blodslægtskab/gift/ingen). Slægtsuafhængig. Teksten »Aarbogen viser ingen fælles ane med dig« (l. 204) er korrekt for to slægter uden fælles ane.
5. **`StartFra.tsx`** (+ `packages/core/src/stamtraeFokus.ts:50-75`): `linjernesStamfaedre(model)` og `slaegtensStamfader(model)` bruger HELE `lineage.list`. »Skift«-panelet viser derfor alle slægters linjer under hinanden (hver med linjenavn som overskrift) og »slægtens stamfader« = første linje i listen (= Reventlows, fordi `list` sorteres på nøgle `slaegt:1:…` før `slaegt:2:…`). Startkæden »seneste fokus → mig → slægtens stamfader« (`vaelgStartFokus`) ender altid i Reventlow, uanset slug. Skal scopes på slægt.
6. **`HomeView.tsx:80-98`**: registret mapper `SLAEGTER` og viser for HVER slægt det samme `personCount` (`persons.length`, hele modellen) og samme `linjer`-tal (`synligeLinjer(model.lineage.list).length`, l. 58) samt de samme udgaver. Med to slægte vises samme tal under begge. Skal tælle pr. slægt.
7. **`AboutView.tsx`**: får `slaegt` (navn/våben OK), men `personCount`, `estateCount`, `linjer` (l. 70) og `about`-afsnit er globale (se 1a). `redaktionensForslag(model, …)` og feedet er også globale.
8. **`PresensView.tsx`** (+ `presens.ts`, `presensLinjer.ts`): Reventlow-specifik (præsenslisten er Reventlows nulevende). Nøgles på `presens_kode`, som er globalt unik, så Walstorp-linjer uden `presens_kode` indgår ikke: **korrekt, ingen kollision**. Problemet er kun at fanen/overskrifterne siger Reventlow og vises under alle slugs.
9. **`EstatesView.tsx`**: kun brødkrumme med `slaegt` (virker); godser/våben er globale, ikke pr. slægt. Walstorp og Reventlow godser blandes på »Besiddelser« og »Våben« (`fetchArms`, `public.ts:153-160`, ingen slægtsfilter).
10. **Linjevisning/stamtræ**: `TreeView` får hele modellen. Stamtræet er et personfokus-træ og virker på tværs; kun startpunktet (5) er slægtsbundet. `Folgesvend.tsx:535,540` sender uvalideret `p.slaegt ?? STANDARD_SLAEGT` ved alias/ugyldigt id (slugs i URL og person matcher ikke).
11. **Søgning**: `SoegView.tsx:84-96` har »Slægt og linje«: »Hele slægten« + alle linjechips på tværs af alle slægter (ingen slægtsgruppering/-filter). `SoegView.tsx:87` lister `SLAEGTER.map(navn)` i hjælpetekst. Personresultater viser kun linjens **navn** (ikke kode), `p.linje`. Mobil `(tabs)/search.tsx` tilsvarende (ikke læst linje for linje).

### 2.4 Hvor vises en linje kun med sin kode (VI-kollision)
- `packages/core/src/sources.ts:42`: `kort: [kode, s. X, nr. Y]` → `bogensNummer(..., 'kort')` (`kildeProveniens.ts:155`) bruges af feedets kilde-§; `optraederSom` (`kildeProveniens.ts:163-168`) sætter altid udgaven foran (»DAA 2018-20, VI, nr. 4« vs »DAA 1939, VI, nr. 4«). Udgaven skiller de to VI'er; **men Walstorp VI og Reventlow V/VI i SAMME udgave 2018-20 (source 1) skiller kun på kode**: der er ingen kollision af selve koden i source 1 (Reventlow I-V, Walstorp VI-VII, Muggele VIII), men læseren ser ikke, hvilken slægt »VI« hører til, og 1939's VI (fynske) vs 2018-20's VI (holstenske Walstorp) er forskellige linjer med samme kode.
- `PersonSide.tsx:118`: etiketten bruger `bogensNummer(…,'fuld')` = »VI. Navn, nr. N« (fuldt linjenavn), men med slægtsnavn fra STANDARD_SLAEGT (se 1a).
- `web/src/components/AboutView.tsx:142`, `mobile/src/app/about.tsx:47`: `Om {lineageNavn ?? 'linje '+kode}`: kun kode, hvis navn mangler.
- `packages/core/src/lineage.ts:157-163,175-176`: **dødt præfiks.** Navn får `slaegtsnavn · ` foran, når kode forekommer i flere slægter (`clansByCode`), men kun `if (l.slaegtsnavn)`, og `l.slaegtsnavn` er den RÅ kolonne. I prod er den NULL på alle grenrækker (kun rod 6 har »Reventlow«). Præfikset udløses altså aldrig; skal bruge `effektivtSlaegtsnavn(rows, id)`. I praksis er navnene forskellige (»Den fyenske Linje« vs Walstorps), så det kun bider, hvis to linjer får samme navn. NB: `clansByCode` er nøglet på kode alene, uanset kilde.
- `web/src/data/presensLinjer.ts:18-20` og redaktionens linjevælgere (`fetchLineages` `redaktionRead.ts:727-745`: `id,source_id,kode,navn`, ingen slægt): redaktionens matchning viser linjer uden slægtsnavn.
- `packages/core/src/matchUdgaver.ts:435`, `generations.ts:63`, `lineage.ts:79-80` nøgler på `source_id:kode`: korrekt og kollisionsfrit så længe `UNIQUE(source_id, kode)` holder (den gør: `lineage_source_id_kode_key`). **Walstorp VI/VII og Muggele VIII må oprettes med source_id=1**, ikke 3, og kode VI i source 1 er ledig i prod.

---

## 3. Slægtskabssøgning (»er vi i familie?«)

- `packages/core/src/relationship.ts` er en ren graf-algoritme over `model.indexes.parentsByChild` (BFS opad, MRCA-sæt). Den kender ingen slægtsgrænser; **virker på tværs, så snart der er en dokumenteret fælles forfader**, også via kvindelinjer (to slægter gift sammen).
- **Ingen fælles stamfar:** `computeRelationship` returnerer `{found:false, label:'Ingen påvist forbindelse'}` (`relationship.ts:405`). `RelateView.tsx:131-141` viser »Aarbogen viser ingen forbindelse … Forbindelsen regnes kun gennem forældre og børn, som bogen angiver dem; ægteskab tæller ikke.« Personsiden viser »Aarbogen viser ingen fælles ane med dig« (`SlaegtskabsLinje.tsx:204`, `slaegtskab.ts:135` `art:'ingen'`).
  - Det er korrekt og ærligt for Walstorp mod Reventlow. Men der er **ingen model for en »formodet fælles agnatisk oprindelse«** uden navngiven forfader: ingen visning, intet datafelt (en forbindelse kræver `family_member`-kanter; konfidens bor på kanterne, invariant 7). Hvis det skal vises, kræver det en designbeslutning (fx en slægt-til-slægt-relation i den polymorfe `relation` (`gren_af`/ny rolle) plus en tekstlinje i RelateView), ellers står den neutrale tekst.
  - Tekstens sidste sætning (»ægteskab tæller ikke«) er fin for de to slægter.
- `RelateView` giver »Vis fælles ane i stamtræet« med `stamtraePath(slug, lcaId)` (`:172`), hvor `slug` er URL-slug (stadig `reventlow` fra `/slaegtskab`, `Folgesvend.tsx:56,739`). Tværs-slægts-forfader vil åbne under Reventlow-slug; funktionelt ok (træet er globalt), men forkert slægtsbjælke.
- Personvælgerens linjehint (`linjeNavnFor`, `slaegtskab.ts:17-22`) viser linjenavn, ikke slægt: to personer med samme navn i to slægter skelnes kun på linjenavn.

---

## 4. Navneregler i `packages/core`

- **`adelsnavn.ts`: generisk, antager ikke Reventlow.** Adelsnavnet er et kildebundet faktum på `lineage` (`faktatype='adelsnavn'`), `byggLinjeAdelsnavne` læser alle linje-fakta. Partiklen »von« står i selve værdien (fx »von Walstorp«), så `formelNavneform` virker, hvis linjerne får faktummet. `erAdelsTitel` er slægtsuafhængig. Fail-closed: ingen regel → `null`.
  - Gotcha: `formelNavneform` (l. 24-25) trimmer `slaegtsnavn` fra fornavnene via `udenSlaegtsnavnTilSidst` UDEN partikel-vagt (modsat `fornavneFoerFoedenavn`). Er slægtsnavnet »Walstorp« mens et navn er »Hans von Walstorp«, bliver fornavne »Hans von« → »Hans von greve von Walstorp«. Sikkert hvis slægtsnavnet gemmes som »von Walstorp« (rod-`slaegtsnavn`), og `lineage_effective_slaegtsnavn` skal så afgøre; skal afklares (uafklaret nedenfor).
- **`slaegtsnavn.ts`: generisk.** `PARTIKLER` indeholder von/van/de/af/zu …; sammenligning er case- og bindestregs-insensitiv. Ingen Reventlow-antagelse.
- **`editionFacts.ts`: generisk i regel.** `PARTIKLER` (l. 181) indeholder `von`; `slaegtsord` (l. 227-233) = `model.slaegtsnavn` + udgavens fødenavne, **filtreret så partikler fjernes**. Problemet er kun inputtet: `model.slaegtsnavn` er altid »Reventlow« (se `findSlaegtsrod`). For en Walstorp-udgave dækker reglen derfor ikke »Walstorp« som slægtsord via slægtsnavnet, kun via udgavens egne fødenavne. Mild: fører til en overflødig omtale-note i stedet for skjult, ikke til forkert skjult data.
- **`statuslinje.ts:44-52` (`navnedel`) er det reelle Reventlow-hul:** en person uden linjeregel, der er »født i slægten« (`foedtISlaegten` = har enhver ikke-teknisk linjenøgle, ikke slægtsspecifik), får `model.slaegtsnavn` = »Reventlow«. En Walstorp-født kvinde uden `adelsnavn`-faktum på sin linje vil blive vist som »Grevinde af Reventlow«/»Reventlow« (gift-delen `giftDele`, `statuslinje.ts:54-110`, bruger samme). Afbødning (data): sæt `adelsnavn`-faktum på ALLE nye linjer, så `personensAdelsnavn` vinder; permanent løsning (kode): slægtsnavn pr. slægt i modellen (`slaegtsnavnFor(model, personId)` via linjens rod).
  - Delt person (samme_som-foldet, i begge slægter) giver `adelsnavnForLinjer` flere regler → `null` (fail-closed), som tilsigtet.

---

## 5. Prod-tjek (SELECT)

- **`slaegt`**: 1 række (id 1 »Reventlow«). Anon har SELECT på `slaegt`, `lineage`, `lineage_scheme`.
- **`lineage`** (7 rækker): id 6 rod (slaegt 1, source NULL, kode NULL, `slaegtsnavn='Reventlow'`), id 1-5 (source 1, kode I-V, `parent=6`, `slaegtsnavn=NULL`, `presens_kode` NULL/NULL/NULL/'I'/'II' for IV/V), id 7 (source 3, kode VI »Den fyenske Linje«, parent 6, `slaegtsnavn=NULL`).
  - Indekser relevante for import: `lineage_source_id_kode_key UNIQUE(source_id, kode)`, `lineage_slaegtsrod_uidx UNIQUE(slaegtsnavn) WHERE parent IS NULL AND slaegtsnavn IS NOT NULL` (hver ny slægt skal have en rod med unikt slægtsnavn), `lineage_presens_kode_uidx` (globalt unik), `lineage_id_slaegt_uidx`.
- **`lineage_scheme`** (3): id 1 (slaegt 1, source 1, stamtavle), id 2 (slaegt 1, source 3, stamtavle), id 3 (slaegt 1, source NULL, presensliste). Unik på `(slaegt_id, source_id, kind)` og `(slaegt_id, kind) WHERE source_id IS NULL`. **Walstorp og Muggele skal have egne stamtavle-skemaer (slaegt 2/3, source 1)**; det er tilladt af indekserne.
- **`lineage_scheme_entry`** (15): scheme 1: I-V; scheme 3: I-II; scheme 2: I-VI + `Stamme-holstenske`, `Stamme-ældre-meklenborgske`. Unik på `(scheme_id, code)`: ingen konflikt mellem schemes, så VI i et nyt source-1-skema er ok.
  - **Vigtigt for visningen:** `stamtavleSkemaOpslag` (`lineage.ts:46-54`) bruger `kilderMedSkema` pr. SOURCE. Source 1 har skema (slaegt 1). Får Walstorp-personer i source 1 en kode VI/VII uden skemaindgang, returneres `null` (»legacy-kode«, `sources.ts:50-54`), og personens kildelinje bliver tom (hverken linje eller nr. vises). Skemaindgange for VI, VII, VIII i source 1 er altså **obligatoriske**, ikke pynt. `byggErStamtavle` (`stamtavleKilder.ts`) er slægtsbevidst og virker.
- **`source`** (4): 1 DAA 2018-20, 2 TNG, 3 DAA 1939, 4 Præsensliste-indledning.
- **Public-funktioner/views der læser slaegt/lineage:** `entitet_offentlig` (definer), `lineage_ancestors`/`lineage_descendants`/`lineage_effective_slaegtsnavn` (generiske, trinvis opad via `parent_lineage_id`), `public_person_source_coordinates` (SECURITY DEFINER; bruger `private.source_record_placement`/`lineage_scheme_entry`, kun person-id/kilde, ingen hårdkodning), `slaegtsnavn_normaliser`, `slaegtsnavn_suffiks_match`, `parse_mentions`. Views: `person_source_coordinate_legacy`, `red_doede_links`. Alle generiske.
- **Data-antagelser:** `lineage_scheme_entry_lineage` (mapping entry→lineage) bruges af klienten til kanoniske linjenøgler; for nye slægte skal `relation_kind='canonical'`-rækker oprettes (ellers falder `keyFor` til rå `slaegt:X:lineage:Y` via lineage-rækken, og `legacy-source:`-nøgle hvis også den mangler: tekniske nøgler skjules i alle visninger, så personen står uden linje).
- `slaegt.status/sorteringsnavn/slug` findes, men ingen klient læser dem.

---

## Konklusion i tre bunker

### Skal ændres før en ny slægt kan vises
1. **Slægtsregister**: `web/src/data/nav.ts:38-51` (`SLAEGTER`, evt. læs `slaegt`-tabellen), plus slug-grammatik, våben (`web/public/vaaben/`), og `mobile/src/components/SlaegtPicker.tsx`.
2. **Slægtsfilter på modellen**: linjelisten, personantal, linjetal i `HomeView`/`AboutView`; `StartFra`/`linjernesStamfaedre`/`slaegtensStamfader` (`packages/core/src/stamtraeFokus.ts`) skal scopes på slægt. Uden dette viser Walstorps forside Reventlows tal og stamfædre.
3. **`PersonSide.tsx:113`**: slægt udledes af linjens `slaegt_id`, ikke `STANDARD_SLAEGT`.
4. **`fetchAbout` / `byggAboutSections`** (`web/src/data/public.ts:478`, `mobile/src/data/about.ts`, `packages/core/src/omSlaegten.ts`): filtrér linjer og vælg slægtens narrativ pr. slægt; **og** redaktionens `SLAEGT_SUBJEKT_ID=1` sentinel, hvis nye slægte skal have egen indledning.
5. **`model.slaegtsnavn` / `findSlaegtsrod`** (`packages/core/src/slaegtsrod.ts`, `statuslinje.ts:44-52`, `editionFacts`): slægtsnavn pr. slægt, ellers viser Walstorp-fødte »Reventlow«. Midlertidig dataløsning: `adelsnavn`-faktum på hver ny linje (»von Walstorp«, »von Muggele«).
6. **Skema- og mapping-data** (ikke kode): `lineage_scheme` (slaegt 2/3, source 1, stamtavle) med entries VI, VII, VIII, og `lineage_scheme_entry_lineage` canonical-rækker; ny rod-`lineage` med unikt slægtsnavn; grenrækker med `source_id=1`.
7. **Præsens-fanen** (`Slaegtsbjaelke`/`Folgesvend.tsx:704`) skal skjules for andre slægter end Reventlow (eller gøres slægtsbevidst).

### Virker allerede
- Hele DB-læselaget (public-funktioner, views, RLS, grants); `UNIQUE(source_id,kode)` tillader VI i source 1 og VI i source 3 side om side.
- Nøgle- og kontekstlaget (`lineageContextKey`, `stamtavleEntries`, `buildLineage`, `buildGenCoords`, `matchUdgaver`, `byggErStamtavle`): alt nøgles på (source, kode) eller lineage-id.
- `SlaegterMenu`, `SlaegtsMaerke`, `Slaegtsbjaelke`, `SlaegtskabsLinje` som komponenter.
- Slægtskabsalgoritmen på tværs af slægter, og visningen »Aarbogen viser ingen forbindelse« uden fælles ane.
- `adelsnavn.ts`, `slaegtsnavn.ts`, `editionFacts.ts` som regler (partiklen »von« håndteres) når de får de rigtige inputs.
- Præsenslisten kolliderer ikke (`presens_kode` null på nye linjer).

### Uafklaret
- Hvordan slægtsnavnet skal gemmes (»von Walstorp« eller »Walstorp« på roden): afgør om `formelNavneform`/`udenSlaegtsnavnTilSidst` giver »Hans von greve von Walstorp« (ingen partikel-vagt i `formelNavneform`) og om `slutterPaaSlaegtsnavn` rammer rigtigt. Bør tjekkes med en test på »von«-navne.
- Skal slægter være **adskilte datasæt i UI** (egen model/filtrering), eller en fælles model med slægtsfiltre? Påvirker Besiddelser, Våben, Søgning (linjechips, filter pr. slægt) og feed.
- Om »formodet fælles agnatisk oprindelse« mellem Walstorp og Reventlow skal modelleres/vises (i dag kun tekstløs »ingen forbindelse«).
- Sortering/bogstav i `SlaegterMenu` for navne med »von« (`sorteringsnavn` i `slaegt` er ubrugt).
- Dødt præfiks i `lineage.ts:161,175` (bruger rå `slaegtsnavn`): skal rettes til arvet navn, hvis to linjer med samme kode også får samme navn.
- Mobil: kun gennemgået overfladisk (dev-only); `(tabs)/search.tsx` og `praesens.tsx` linje for linje ikke læst.
- Ikke gennemgået: tests, `Redaktion.tsx`-matchningens slægtsvisning (`fetchLineages` viser ikke slægt).
