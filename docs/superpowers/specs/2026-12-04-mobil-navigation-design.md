# Mobilappens navigation — design

Dato: 2026-12-04 · Status: **godkendt af projektejeren 5/12** · Gren: `docs/mobil-navigation`
· Tegninger og faser: `docs/design/2026-12-05-mobil-navigation-overdragelse.md` (valgene fra lærredet 5/12 står dér
og går forud for dette dokument, hvor de er mere præcise)

Brainstorm 30/11 og 4/12 (session »DAA - mobilapp«). Næste skridt efter godkendelse: tegninger i Claude Design
(samme designsystem som webredesignet), derefter overdragelsesdokument og faseplan med én PR pr. fase.

## 1. Hvorfor

Webredesignet (fase 0-9) gav web et årbogsniveau og et slægtsniveau (`/` og `/slaegt/<slug>/…`). Mobilen har
ikke fået den oprydning, og det ses:

- **Årbog og slægt blandes sammen.** Forsidens top viser DAA's logo og »Danmarks Adels Aarbog«, men lige under
  »Slægten Reventlow«; ved scroll står DAA's logo med navnet »Reventlow« i topbjælken.
- **Tal uden budskab.** Forsidens tre tællere (personer · linjer · besiddelser) siger ikke meget; personkortene
  nedenunder er det interessante.
- **Dubletter.** Fanerne (Hjem · Stamtræ · Slægtskab · Søg · Konto) og menuens ni punkter overlapper på tre
  punkter (Stamtræ, Slægtskab, Søg); Bogmærker står både i topbjælken og i menuen. Det strider mod
  beslutningen fra juli: faner = handlinger, menu = emnekatalog uden dubletter.
- **Intet slægtsniveau.** Om slægten, Besiddelser, Kort, Våben og Præsens kan kun nås via menuen og hører
  implicit til Reventlow. Slægtslisten i `SlaegtPicker.tsx` er hårdkodet.
- **Gammel tekst:** menuen kalder stadig våbnet »Autoriseret våben« (droppet 13/11).

Det haster, fordi flere slægter er på vej: de uddøde slægter fra trin 7b (Walstorp, Muggele m.fl.) og derefter
Bardenfleth, som har nulevende medlemmer.

> **Afhængighed — læs først (§12a):** Hjem, Kort, Søg og »Din forbindelse« er defineret på tværs af alle slægter.
> Mobilen henter i dag hele databasen ved opstart og regner forsiden ud på telefonen. Det bærer ikke mange
> slægter; det er præcis hastighedsproblemet i #622. Navigationen kan bygges i faser før #622, men de dele, der
> læser på tværs af slægter, skal bygges på den dataadgang, #622 lander på — ikke på dagens helmodel.

## 2. Præmisser (afgjort af projektejeren)

| # | Præmis | Afgjort |
|---|---|---|
| P1 | Mobil beholder faner + venstremenu; web og mobil er bevidst forskellige (opslagsværk vs. lomme-ledsager), men deler ordforråd og adresser. | 9/7, bekræftet 4/12 (valg A) |
| P2 | **Appen er kun for medlemmer/abonnenter.** Man behøver ikke stå i en slægt, men man er altid logget ind. | 4/12 |
| P3 | Kortet skal kunne vise **hvad der er sket der, hvor man står** (»DAA's Google Maps«): står man foran et gods, ser man hvem i årbogen der var knyttet til stedet. | 4/12 (genoptager formål B fra kort-brainstormen 1/12) |
| P4 | Flere slægter kommer snart; registeret over slægter skal være med fra start. | 4/12 |
| P5 | Fanen med brugerens eget træ hedder **»Dit stamtræ«**. | 4/12 |

## 3. Grundreglen

> **Kun fanen Slægterne har en valgt slægt. De fire andre faner er altid de samme.**

Dagens forvirring kommer af en skjult, global »valgt slægt«, som både forside, stamtræ og topbjælke læser.
Fremover starter hver fane altid samme sted:

| Fane | Starter altid i | Påvirkes af valgt slægt? |
|---|---|---|
| Hjem | Årbogens forside | Nej |
| Slægterne | Listen over slægter → slægtens side | **Ja (den eneste)** |
| Dit stamtræ | Dig, eller din valgte nærmeste forfar | Nej |
| Kort | Der hvor du står | Nej |
| Søg | Alle slægter | Nej |

Forbindelser mellem fanerne sker gennem **links man selv trykker på** og som har en adresse (fx »Vis min
forbindelse« på slægtens side åbner Dit stamtræ med en sti) — aldrig gennem tilstand, der skifter i det skjulte.

## 4. Bundmenuen (faner)

```
   🏰         🛡           🌳            🗺         🔍
  Hjem    Slægterne   Dit stamtræ      Kort       Søg
```

- **Hjem:** eget ikon — stiliseret borg/slot med tårne (tegnes; findes ikke i ikonbiblioteket, jf. `BookmarkIcon`).
- **Slægterne:** generisk våbenskjold.
- Rækkefølge: fra det fælles (årbogen, slægterne) over det personlige (dit træ, hvor du står) til værktøjet (søg).
- Fem faner er grænsen; der tilføjes ikke flere.

Forsvinder som faner: **Slægtskab** (bor nu i Dit stamtræ, §7), **Konto** (bliver Min side i menuen, §10).

## 5. Hjem — årbogens forside

Oppefra:

1. **Hoved der folder sig sammen (bevares fra i dag, projektejeren 4/12):** Adelsforeningens logo står stort
   øverst med »Danmarks Adels Aarbog«; når man scroller ned, glider hovedet væk, og logo + navn står i lille
   udgave i topbjælken (dagens mekanik: `HomeTopBar` `showBrand` ved 120 px scroll). Ændringen er kun indholdet:
   ingen »Slægten Reventlow« og ingen tal i hovedet, og topbjælkens lille udgave siger DAA — ikke »Reventlow«.
2. ~~**Dagens blad:** ét stort kort (dagens person / på denne dag / jubilæum), valgt fra alle slægter
   (projektejeren 4/12).~~ **Fjernet 6/12 (projektejeren):** forsiden har ikke Dagens blad; »dagens person« er
   slået fra i strømmen som på web.
3. **Dine slægter:** vandret række med våben + navn for de fastgjorte slægter (§6). Tryk → slægtens side.
   Har man ingen fastgjort: ét kort »Find dine slægter« → Slægterne.
4. **Strømmen af kort** som i dag (`@daa/feed`), men på tværs af slægter.

Hvert navn bærer sit eget mærke: DAA med DAA's logo, en slægt med sit våben. Tallene flytter til slægtens side.

## 6. Slægterne

**Listen:** fastgjorte slægter øverst, derefter alle fra A til Å, med våben, navn og én linje
(fx »412 personer · DAA 2018-20«). Søgefelt øverst, når listen bliver lang. Fastgørelse gemmes på telefonen
(som bogmærker). Slægter fra brugerens eget træ kan *foreslås* til fastgørelse, men fastgøres ikke automatisk.

**Slægtens side** ser ens ud for alle slægter:

1. Hoved: slægtens våben + navn + kort tekst (udgave, antal personer og linjer — her giver tallene mening).
   Samme sammenfoldning som forsiden: våbnet står stort og ender i lille udgave i topbjælken med slægtens navn
   (forslag; så genkender man mønsteret fra forsiden).
2. **Din forbindelse** (ét kort, se nedenfor).
3. Indgange: **Stamtræ** · **Slægtens kort** · **Besiddelser** · **Våben** · **Om slægten** · **Præsens**
   (Præsens kun hvor slægten har nulevende, fx Bardenfleth; uddøde slægter viser den ikke).

**Din forbindelse** har tre trin:

| Forbindelse | Kortets tekst | Slægtens stamtræ åbner |
|---|---|---|
| Din slægt (du/din forfar står i den) | »Din plads i slægten: X-linjen, du nedstammer fra Y« | Foldet ud ved din gren, du markeret |
| I dine aner (gennem et ægteskab) | »Din tipoldemor Z var født af denne slægt« + **Vis min forbindelse** | Ved slægtens start |
| Ingen kendt forbindelse | »Årbogen viser ingen forbindelse« | Ved slægtens start |

»Slægtens start« = som stamtræet i dag (`Viser · Skift ▾` med linjernes stamfædre, `linjernesStamfaedre` /
`slaegtensStamfader` i `packages/core/src/stamtraeFokus.ts`). Reventlows seks linjer hænger ikke sammen gennem en
kendt fælles ane i data, så der findes ikke én »stamfar« at åbne ved; andre slægter kan have én.

Sidste trin formuleres ærligt (invariant 7): »ikke fundet« må ikke lyde som »findes ikke«. Usikre led
(`konfidens` ≠ sikker) vises som usikre. **Vis min forbindelse** åbner Dit stamtræ med stien tegnet ind.

**Slægtens stamtræ** er stamtavlen: efterkommerne i slægtens linjer, linjer som indgange — bogens form.
**Slægtens kort** er spor 4 i `2026-12-02-kortvisning-design.md` (formål A: udbredelse over tid, lag- og
periodevælger, klik → godsside eller stedside `/sted/<id>`), uændret; dette design placerer det blot på slægtens
side. Kortdesignets »linjefilter → slægtsfilter, når 7b lander« (D) gælder fortsat. Begge er sider under
slægten, ikke fanerne.

## 7. Dit stamtræ

Anetavlen: træet med udgangspunkt i brugeren. Samme træ-komponent som slægtens stamtræ, andet startpunkt.

- **Første gang:** »Hvem er du i årbogen?« Vælg dig selv — eller, hvis du ikke kan ses (levende personer er
  skjult uden samtykke, invariant 8), **din nærmeste afdøde forfar** (»X er min farfar«). Kan springes over.
- **Uden valgt person:** fanen viser kun valget ovenfor + »Udforsk en slægts stamtræ« → Slægterne. Aldrig et tomt træ.
- **Slægtskabsfinderen bor her:** knappen **»Er vi i familie med …?«** → vælg en person → stien tegnes i dit træ
  (stamtræets eksisterende Spor-linje). Forskere kan skifte startpunkt fra »dig« til en anden person.
- **Andre døre ind til samme funktion:** personsiden (»Hvordan er jeg i familie med X?«), slægtens side
  (»Vis min forbindelse«) og forsidens slægtskabskort. Alle åbner Dit stamtræ med stien.

Dagens fælles `focusId` i `useStore` (læses af både stamtræ og forside) deles op: Dit stamtræ har sit startpunkt
(dig), slægtens stamtræ sit (slægtens start, §6).

## 8. Kort

**Forhold til kortdesignet:** `2026-12-02-kortvisning-design.md` udskød formål B (»her hvor jeg står«, linje 28)
til et eget issue. Dette design **genoptager formål B som Kort-fanen** (projektejeren 4/12). Formål A (slægtens
udbredelse, spor 4) er uændret og bor på slægtens side (§6). Stedsiden `/sted/<id>` fra spor 4 er også
klikmålet i Kort-fanen.

Starter **der hvor du står** (kræver lov til placering; uden lov: Danmark i hele billedet + en knap »Vis hvor
jeg er«).

- Viser alle slægter: godser, steder og begivenheder nær dig; tryk på et punkt → stedsiden: hvem i årbogen der
  var knyttet til stedet (personer, ejere, begivenheder, år).
- **Placeringen sendes ikke til vores database.** Med dagens helmodel er alle kortpunkter hentet
  (`useGeoOnMount` → `geo.points`), og »nær mig« er et afstandsfilter på telefonen. Men kortfliserne hentes fra
  Protomaps' hostede tjeneste, så det udsnit, man kigger på, går dertil — som på alle webkort. Selvhost før
  lancering (review 37 C12) fjerner det. Når data hentes pr. side (#622), kan »nær mig« kræve et kald med et
  område; det skal da sende et groft udsnit, ikke den præcise placering.
- Synligt filter: »Alle slægter« + dine fastgjorte som genveje. Brugeren vælger selv; filteret står på skærmen.
- **Begrænsning at kende:** kun en del af steder og godser har koordinater (spor 2 gav ~530 sæt). Står man ved et
  gods uden punkt, sker der intet. #602 (redaktøren placerer steder på kortet) bliver derfor vigtig for denne fane.

## 9. Søg

Én fane, alle slægter: personer, slægter, godser og steder. Resultat → personside, slægtens side, godsside eller
kortet centreret på stedet. »Er vi i familie?« er ikke længere en del af Søg (§7).

## 10. Venstremenuen (☰) og topbjælken

**Topbjælken:** ☰ · DAA's logo + navn · bogmærkeikon (med antal). I dag har kun Hjem denne bjælke; den
skal stå på alle faner (afgjort, §15). På slægtens sider står slægtens
våben + navn i stedet for DAA's. På forsiden og slægtens side dukker logo/våben først op i bjælken, når det
store hoved er scrollet væk (§5, §6).

**Menuen** er kort, fordi slægtsindholdet nu ligger under Slægterne:

1. **Min side** øverst: dit navn eller »Det er mig«, bogmærker, log ud, indgang til redaktionen (kun redaktører).
   Følger web #629; mobilens del er #628.
2. **Om appen / hjælp.** (»Om årbogen« udelades, til der er tekst — projektejeren 4/12.)
3. Nederst: version, kilder og rettigheder.

Ingen fane gentages i menuen.

## 11. Adresser

Mobilen bruger webs adresser (URL-grammatikken øverst i `web/src/data/nav.ts`), så et delt link åbner det samme
sted. Mobilens gamle adresser omdirigeres, som web gør med `omdiriger`.

**Findes på web i dag — mobilen tager dem:**

| Indhold | Webs adresse | Erstatter på mobil |
|---|---|---|
| Forside | `/` | `/` |
| Slægtens side | `/slaegt/<slug>` | `/about` |
| Slægtens stamtræ | `/slaegt/<slug>/stamtrae[?fokus=id]` | `/tree` (delvis) |
| Besiddelser (+ slægtens kort i dag) | `/slaegt/<slug>/besiddelser[?visning=kort]` | `/estates`, `/kort` (delvis) |
| Våben | `/slaegt/<slug>/vaaben` | `/arms` |
| Præsens | `/slaegt/<slug>/praesens` | `/praesens` |
| Person | `/person/<id>` | `/person/<id>` |
| Besiddelse | `/besiddelse/<id>` | `/estate/<id>` |
| Er vi i familie? (stien) | `/slaegtskab[?a=&b=]` | `/relate` |
| Søg | `/soeg[?q=]` | `/search` |
| Min side | `/min-side`, `/min-side/bogmaerker` | `/konto`, `/bogmaerker` |

**Nye — skal aftales med web, før de bruges:**

| Indhold | Forslag | Bemærkning |
|---|---|---|
| Slægterne (registeret) | `/slaegter` | Findes ikke på web. |
| Dit stamtræ | fx `/dit-stamtrae` | **Ikke `/stamtrae`**: det er en gammel webadresse, der i dag omdirigeres til slægtens stamtræ; at genbruge den ændrer, hvad gamle links viser. Stien vises via `/slaegtskab?a=<dig>&b=<id>`. |
| Kort-fanen (her hvor jeg står) | fx `/kort-her` | **Ikke `/kort`**: også en gammel webadresse med omdirigering. |
| Slægtens kort som egen side | `/slaegt/<slug>/kort` eller fortsat `besiddelser?visning=kort` | Afgøres med spor 4. |
| Stedside | `/sted/<id>` | Allerede besluttet i kortdesignets spor 4. |

## 12. Uden for dette design

- **Login-krav og abonnement** (P2): eget spor (Supabase Auth, adgangsregler, Apples gennemgang kræver en
  demokonto). Navigationen antager blot, at brugeren er logget ind. Logget ind ≠ må se levende: invariant 8
  gælder fortsat, derfor valget af nærmeste afdøde forfar i §7.
- **Hastighed:** mobilen bruger hverken webs færdigpakkede forside (`/api/forside-data`) eller personsidernes
  cache (`personDetaljeCache`). Hastighedsarbejdet i POC'en er stoppet (3/12); mobilen føjes til #622.
- **Protomaps på telefonen:** løst 5/12. Nøglen manglede i `mobile/.env`; med nøglen og en ny build viser
  telefonen kortet.

## 12a. Afhængighed: data pr. slægt (#622)

**Sådan henter mobilen i dag** (`mobile/src/data/load.ts`): `person`, `family_member`, `relation`, `estate`,
`lineage` m.fl. hentes **i deres helhed, uden afgrænsning til en slægt**, og forsiden regnes ud på telefonen.
Slægtsnavnet tages fra én slægtsrod (`slaegtsrodensNavn` → `findSlaegtsrod` vælger den laveste rod med navn).
Slægtslisten i `SlaegtPicker.tsx` er hårdkodet (Reventlow + tre »kommende«); web har tilsvarende `SLAEGTER` i
`nav.ts` med kun Reventlow.

**Konsekvenser, når flere slægter er indlæst:**
- Modellen vokser med hver slægt; opstartstiden med den (#622's kerneproblem).
- Personer fra nye slægter kommer med i den samme model som Reventlow. Skærme, der i dag antager én slægt
  (stamtræets linjer, »Slægten Reventlow«), kan vise dem som en del af Reventlow, indtil de afgrænses. Det bør
  måles, når 7b's første slægt er i prod.
- Databasen har allerede byggestenene: tabellerne `slaegt` og `person_slaegt_membership` og `lineage.slaegt_id`.

**Hvad det betyder for faserne:**

| Del | Kan bygges på dagens helmodel? |
|---|---|
| Faner, adresser, menu, topbjælke (fase 2) | Ja — ren navigation |
| Hjem's hoved, Dagens blad, Dine slægter (fase 3) | Ja; strømmen på tværs af slægter følger med helmodellen, så længe den holder |
| Slægterne-listen og slægtens side (fase 4) | Delvis: listen skal læses fra `slaegt` frem for hårdkodet; siderne skal afgrænses pr. slægt |
| Dit stamtræ (fase 5) | Ja for én slægt; på tværs af slægter følger med helmodellen |
| Kort »her« (fase 6) | Ja med helmodellen; ved data pr. side kræver det et områdekald |
| Din forbindelse trin 2 (fase 7) | Kræver koblinger mellem slægterne og formentlig stisøgning på serveren |

**Regel:** de dele, der læser *på tværs af slægter*, bygges som et lag, der kan skifte fra helmodel til
data pr. side uden at skærmene ændres — ikke direkte mod `useStore().model`. Nye funktioner, som appen kalder,
følger CLAUDE.md: `c1`-listen i `db-verify.sql`, udgangspunkt `authenticated` (appen er kun for medlemmer),
inputlofter.

## 13. Hvad rammer prod?

**Faserne 2, 3 og 5:** intet — ren app-kode, og mobilen er ikke i prod.
**Fase 4:** at læse slægtslisten fra `slaegt` kræver, at appen må læse tabellen (adgang tjekkes; evt. ny grant
med begrundelse i `docs/decisions.md`).
**Fase 6-7 og #622:** nye funktioner til områdekald og stisøgning på serveren → egen delspec med prod-ceremoni.

## 14. Faser (grov skitse — detaljeres i overdragelsesdokumentet)

1. **Tegninger i Claude Design:** faner, forside, Slægterne + slægtens side, Dit stamtræ (inkl. første gang),
   Kort, menu; borg- og skjoldikon. Varianter side om side.
2. **Faner og adresser:** ny fanestruktur, nye adresser med omdirigering, Konto → Min side i menuen,
   menuen ryddet (»Autoriseret« væk).
3. **Hjem:** nyt hoved, Dagens blad, Dine slægter; tællerne væk.
4. **Slægterne + slægtens side:** liste med fastgørelse, slægtens side med indgange; Din forbindelse i første
   omgang kun trin 1 og 3.
5. **Dit stamtræ:** første gang-valg, slægtskabsfinderen flyttet ind, opdeling af `focusId`.
6. **Kort »her hvor jeg står«:** placering, nær-mig-liste, slægtsfilter.
7. **Din forbindelse trin 2** (gennem ægteskaber), når der er koblinger mellem slægterne i data.

Hver fase: én PR med »mobil:«-linje, skærmbilleder før/efter, `npm test` i `mobile/`, paritetstesten opdateret
hvis mobilen begynder at læse en ny tabel/RPC.

## 15. Spørgsmål (alle afgjort)

Besvaret 4/12:

1. »Om årbogen« udelades for nu (§10).
2. Dagens blad vælges fra alle slægter (§5).

Afgjort 5/12 (projektejeren fulgte anbefalingen):

3. **Nye adresser og web:** navnene aftales nu (§11) og skrives ind i webs URL-grammatik, først når web får
   funktionen eller appen får delbare links (universal links). Web bygger ikke tomme sider for mobilens skyld.
4. **Topbjælke på alle faner:** ja, så ☰ (og dermed Min side) og bogmærker kan nås overalt. På Kort og Dit
   stamtræ smelter den sammen med skærmens egen titellinje (☰ · titel · bogmærke), så kort og træ ikke mister
   højde. Logo/våben kun på Hjem og slægtens side (sammenfoldende).
5. **Rækkefølge mod #622:** fase 1 (tegninger) → 2 (faner, adresser, menu, topbjælke) → 3 (Hjem) → 5 (Dit
   stamtræ) bygges nu på helmodellen. Fase 4 (Slægterne), 6 (Kort »her«) og 7 (Din forbindelse trin 2) venter
   på, at #622 punkt 1 har et design for dataadgangen. Når 7b's første slægt er i prod: mål, om dens personer
   blandes ind i Reventlows skærme (§12a).

## 16. Afklaret undervejs

- **Protomaps på telefonen (4/12):** appen viser beige baggrund med prikker = kortlaget mangler, fordi
  `EXPO_PUBLIC_PROTOMAPS_KEY` ikke er med i mobilens build (`protomapsKilde` giver `null` uden nøgle).
- **#622:** mobilen er tilføjet som punkt (issue-kommentar 4/12).
