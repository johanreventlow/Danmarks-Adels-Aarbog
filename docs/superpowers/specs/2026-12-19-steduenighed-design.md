# #731: uenighed om sted mellem udgaver — personside og kort

Dato 2026-12-19 · issue #731 (udvidet) · bygger på #687 (PR #730). Web og mobil samtidig. Ingen databaseændring.

Status: B1, B2, kortreglerne og noten godkendt af projektejeren 19/12. Revideret efter Opus-review 19/12 (B-1, B-2, V-1–V-9, M-1–M-5);
re-review samme dag: GO med N-1–N-4, som er skrevet ind.

## Hvorfor

Person 819 (= 1668) har samme dødsdato i begge udgaver. DAA 1939 skriver »paa Etelsen«, DAA 2018-20
»på Frederiksberg«. Begge er læst rigtigt ind. I dag:

- **Personsiden** sammenligner kun dato og tekst. Datoen er ens, så der vises ingen uenighed, og stedet udelades, fordi
  kandidaterne har to forskellige steder (#687, V2). Læseren ser hverken stedet eller uenigheden.
- **Kortet** (Livsrejse, Slægtens kort) viser begge dødssteder som to begivenheder, fordi `buildGeo` lægger alle
  udgavers fakta på den kanoniske person uden at skelne.

## Målt i prod 19/12 (læsning; afdøde, synlige personer; kun afklarede `samme_som`)

- **Personsiden:** 47 par, hvor begge udgaver har en værdi af samme type og hver sit sted. Grov sortering ud fra navnene:
  ca. 10 klart uenige (ca. 9 med samme dato), resten mest stavemåder, dobbelte steder eller forskellig præcision
  (Husum/Husum Slot).
- **Kun sted i den ene udgave:** 23 fakta; 15 med samme sted, 8 med et andet. Af de 8 er 5 dobbelte steder
  (Kirkegaard/Kirkegård), 2 ægte (237, 681) og 1 tvivlsomt (530).
- **Kortet, personbegivenheder:** 61 par med forskelligt sted. I 30 har begge steder et punkt og vises begge i dag. I 4
  har kun den ældre udgaves sted et punkt. 159 par har samme sted med punkt og tegnes to gange samme sted.
- **Kortet, vielser:** 40 par af vielser for samme ægtepar (39 ægtepar) har forskelligt sted, 74 samme sted.

## Beslutninger

- **B1 (projektejeren 19/12): kortet viser kun den nyeste udgaves sted.** Den nyere udgaves forfatter har haft de gamle
  oplysninger foran sig. Samme princip som leveårene (decisions 2026-11-24).
- **B2: den ældre udgaves sted slettes eller underkendes ikke.** Vi ved ikke i det enkelte tilfælde, om ændringen er en
  rettelse eller en fejl. Påstanden bevares (invariant 1), og uenigheden står på personsiden.

## Design 1: kortet (`packages/core/src/buildGeo.ts`)

1. Pr. kanonisk person og begivenhedstype: har den kanoniske post (`cid(id) === id`) et faktum med et gyldigt sted,
   bruges kun dens fakta. Ellers bruges aliasernes som i dag (flere aliaser: alle). Gyldigt sted = navn og ikke typen
   `relativ_henvisning`, uanset om stedet har et punkt.
2. **Mangler den nyeste udgaves sted et punkt, vises den ældres ikke i stedet.** Ellers ville kortet vise et sted, den
   nyeste udgave ikke nævner (317: Kiel mod Haderslev). Det rammer 4 begivenheder (39, 292, 317, 912); de får et punkt
   ved at placere stedet i kortredaktøren.
3. Flere fakta af samme type i den kanoniske post bevares alle (bisat ét sted, senere flyttet).
4. **År og detalje arves ved samme sted.** Udelades et alias' faktum med samme `sted_id` som det beholdte, arver det
   beholdte punkt år og detalje, hvis det selv mangler dem, og aliaserne er enige. Aldrig fra et andet sted. (Målt: 1 begravelse ville ellers
   miste sit årstal og falde ud af periodefilteret.)
5. **Vielser.** `collapseSameAs` giver `aeldreFamilier` videre, beregnet af de rå `unions`, før id'erne omskrives:
   familier med mindst ét alias som part, når samme kanoniske par (uden hensyn til rækkefølge) også har en familie med
   kun kanoniske parter. `p2 = null` er aldrig et par (to ukendte hustruer kan være to personer). En ældre families
   vielse udelades kun, når den kanoniske familie har en vielse med gyldigt sted. Regel 2-4 gælder også her.
   Par uden en ren kanonisk familie vises som i dag (målt: 3 par, heraf 1 med forskellige steder).
6. Både web (`model.ts`) og mobil (`load.ts`) skal give `aeldreFamilier` til `buildGeo`; det låses i paritetstesten,
   fordi en glemt valgfri parameter ellers fejler tavst.
7. Forudsætning som 24/11: den kanoniske post er den nyeste udgave.
8. Kortet følger altid den nyeste udgave, også når læseren har valgt en ældre udgave på personsiden.
9. **Følger:** Livsrejse, Slægtens kort og mobilens kort får færre punkter og lavere tal. Mobilens stedsøgning finder
   ikke længere et sted, der kun havde en udeladt begivenhed.

## Design 2: personsiden (`packages/core/src/editionFacts.ts`)

Gælder, når en udgave er valgt. Uden valgt udgave er alt som i dag (V2 og V3 uændret).

1. **Linjens eget sted** = stedet på den valgte udgaves egne fakta i linjen (`art = 'egen'`), ikke redaktørens fakta
   eller rækker uden udgave. Er der flere forskellige egne steder, vises intet sted og ingen stednote.
   Har linjens fakta intet sted, er den valgte udgaves egne kun-sted-fakta af typen linjens eget sted, når de er enige om
   ét sted. Er de uenige, udfyldes stedet ikke.
   Har linjen stadig intet udgaveeget sted, gælder V2 for visningen, og der gives ingen stednote.
2. **Tomt sted** må kun udfyldes af en udgave, hvis værdi giver ✓ (som V2), eller af dens kun-sted-fakta (pkt. 5), og
   kun når de er enige om ét sted. Kun-sted-fakta udfylder kun, når typen har én linje. »1700« må aldrig få stedet fra en udgave, der skriver »1701«.
3. **Forenelige steder** = samme `stedId`, eller det ene ligger under det andet (forælderkæden, alle led), eller det ene
   navn står i det andet som sammenhængende hele ord, uden forskel på store og små bogstaver og med Unicode-ordgrænser
   (»Lund« står ikke i »Lundø«; `\b` må ikke bruges). Alt andet er en **modsigelse**.
   **Hvad sammenlignes:** ved ens værdi kun de fakta, der giver linjen ✓; er mindst ét af deres steder foreneligt med
   linjens, gives ingen note. Et kun-sted-faktum sammenlignes med alle den valgte udgaves linjer af typen: er det
   foreneligt med mindst én, gives ingen note; ellers står noten kun på den første.
   Accepteret rest: »Lund« mod en »Lund Kirke« i et andet sogn skjules, og stavevarianter vises som uenighed, til
   stederne er lagt sammen.
4. **Ens værdi, modsigende sted:** ny noteart `sted` i stedet for `enig` (`giverEnig` kaldes ikke).
   - Værdien rummer en dato: »DAA 1939 har samme dato, men angiver stedet: Etelsen«.
   - Ellers: »DAA 1939 angiver stedet: Etelsen«. Flere modsigende steder adskilles med »; «.
   - Står et af stednavnene i selve den ens værdi, gives ingen note: teksterne er enige, kun registret er forskelligt.
   - »Angiver« og ikke »skriver«, fordi navnet er stedregistrets og ikke bogens ordlyd.
5. **Kun-sted-fakta** (sted, men ingen dato eller tekst), når en anden række (også en vist række uden udgave) har
   en værdi af typen:
   - De kommer aldrig i den almindelige pulje og sammenlignes aldrig som tekst. De ødelægger derfor aldrig et ✓ og giver
     aldrig en ekstra linje ved siden af en dateret linje i samme udgave.
   - Har den valgte udgave en værdi: foreneligt sted giver ingen note, modsigende sted giver »angiver stedet: …«.
   - Har den valgte udgave selv kun stedet: stedet bliver linjens værdi. Den anden udgaves værdi står under »Kun i …«,
     når stederne er forenelige eller den anden intet sted har. Modsiger de hinanden, står den som »skriver« med sted.
   - De springes fortsat over som reference for relative datoer og ændrer ikke standardudgaven.
   - Har begge udgaver kun et sted (V3), bruges pkt. 3 i stedet for tekstsammenligning: Husum mod Husum Slot er ikke en
     uenighed. Modsiger de hinanden, er noten fortsat »skriver«, for stedet er selve værdien.
6. **Forskellig værdi:** »DAA 1939 skriver: 1700 · Tønningen«. Stedet ligger i et særskilt felt pr. værdi, aldrig limet
   på teksten (som sammenlignes igen i `faktaVisning.ts`). Det sættes kun, når værdien er sikker, har ét entydigt sted,
   og stedet ikke allerede står i værdien. Det vises kun, når det modsiger linjens sted, eller linjen intet sted har.
   Samme felt bruges i »Kun i …«, hvor det altid vises, så bisættelse og andre flerværdityper ikke mister stedet.
7. Markerede og dæmpede poster giver aldrig en stednote (som #687).
8. **Forælderkæden.** Den fælles select-streng får `faktatype` og `place.parent_id`. Databasen har ingen fremmednøgle på `parent_id`,
   så resten hentes med `place.select('id,parent_id').in('id', …)`, led for led, højst 6 led og med værn mod cyklus.
   Opslaget sker kun, når samme type har to forskellige `stedId`, så de fleste sider får intet ekstra kald.
   `StedForFaktum` får `forfaedre`. **Fejler opslaget, regnes alle forskellige steder som forenelige** (gælder
   noterne og pkt. 5 og 6), så et netværksudfald ikke ligner uenighed. Linjens eget sted vises stadig.
   Har begge udgaver kun et sted, og er stederne og navnene forskellige, gives hverken ✓ eller »skriver«: den andens sted
   står under »Kun i …«, så det ikke forsvinder (✓ vises ikke for læseren).
9. **Præciseringer fra kodereviewet 19/12.**
   - Kun-sted-fakta bruges kun til at sætte et sted på linjen, når ingen af linjens umarkerede fakta har et sted. En
     anden udgaves kun-sted-faktum udfylder kun, når den udgave ingen værdi har af typen, eller dens værdi giver ✓.
   - Kun en udgaves egne fakta (`art = 'egen'`) kan give en stednote eller udfylde et sted, og kun linjer, der er den
     valgte udgaves egne, kan få en stednote. Den valgte udgaves egne kun-sted-fakta må derimod sætte stedet på enhver af
     dens viste linjer uden sted, også når datoen kommer fra redaktøren eller en række uden udgave.
   - Nævner den valgte udgave selv stedet i et kun-sted-faktum, giver et kun-sted-faktum med samme
     sted hos den anden ingen note. Det gælder ikke den andens daterede fakta: samme dato med hver sit sted vises altid.
   - Viser udgavens »skriver« på linjen allerede stedet, gentages det ikke i en stednote.
   - En udgave, der har både et foreneligt dateret faktum og et modsigende kun-sted-faktum, får en stednote for det sidste.
   - Ved ukendt kæde flyttes et sted kun til »Kun i …«, når ingen af den valgte udgaves linjer har samme sted eller et navn,
     der rummer det andet.
   - Kendte rester: har den valgte udgave intet af typen, eller flere linjer uden sted, kan en anden udgaves kun-sted ved
     siden af dens egen dato mangle (kun-sted ved siden af egen dato i samme
     post: ingen tilfælde i prod 19/12; kun-sted alene mod flere linjer eller en tredje udgaves dato: ikke målt); en anden udgaves kun-sted vises ikke, når dens egen dato er en anden end linjens (det ses, når læseren
     vælger den udgave); er to andre udgaver uenige om stedet på en linje uden sted, vises ingen af dem; en hovedposts kun-sted vises ikke, når kun en markeret post har en værdi; en tekst uden registreret
     sted (»begravet i X«) kan få et udfyldt sted ved siden af.

## Data ved siden af koden

Dobbelte steder vises ellers som uenighed. De lægges sammen i Redaktion → Steder af projektejeren, efter at bogens tekst
og kortpunktet er tjekket. Den målte liste er i `docs/reviews/2026-12-19-dobbelte-steder.md`.

## Ikke med

- Vielsens sted i personsidens familieblok. Følge: for de 40 par af vielser med forskelligt sted ses den ældre udgaves
  vielsessted ikke længere nogen steder for læseren (før på kortet, når stedet havde punkt). Det bevares i databasen.
- Automatisk afgørelse af, hvilken udgave der har ret.
- Sammenligning af begravelse mod bisættelse på tværs af udgaver.

## Færdigbevis

- Kernetests (opdigtede data), kort: ældre sted udelades; nyeste uden sted falder tilbage; nyeste uden punkt giver intet
  punkt; to bisættelser bevares; år og detalje arves kun ved samme sted. Vielse: to udgaver giver ét punkt; kun ét alias;
  `p2 = null` med to familier bevares; ingen ren kanonisk familie er som i dag; kanonisk vielse uden sted falder tilbage.
- Kernetests, personside: ens dato med andet sted giver note og eget sted; kun-sted med samme sted i begge retninger giver
  ingen uenighed; samme udgave med både dateret og kun-sted række; kun-sted med modsigende sted i begge retninger; uden
  valgt udgave uændret; over/under i to led; fejlet kædeopslag giver ingen note; teksten nævner selv stedet; flere egne
  steder; flere steder i den anden udgave; tomt sted udfyldes ikke ved anden dato; redaktørens sted giver ingen note;
  bisættelse med anden dato og andet sted; »Lund« mod »Lundø«.
- Kernetests fra re-review: dateret række uden sted plus egen kun-sted-række mod et andet sted (N-1); to linjer mod ét
  kun-sted-faktum, og to bisættelser, hvor kun den ene har samme dato (N-2); fejlet kædeopslag, når den valgte udgave
  kun har et sted (N-4).
- Tests i `editionFactsSted.test.ts`, der låser den gamle adfærd (✓-udgave med andet sted, »aldrig sted på skriver«,
  »har en anden medlemsrække en værdi«, flerværdi »ANDET sted blokerer«), ændres med vilje og nævnes i PR'en.
- Paritetsblok for select-strengen, kædeopslaget og `aeldreFamilier`. Core, web, mobil, `tsc --noEmit`, web build og e2e grønne.
- Preview: 819 viser dødsdatoen med »· Frederiksberg« og noten om Etelsen og ét dødssted i Livsrejse. Desuden 320, 414,
  237 og 287.
- Antal kortpunkter før og efter: faldet skal svare til de udeladte fakta, talt på forhånd. Intet andet må forsvinde.
- B1 skrives i `docs/decisions.md` i samme PR.
