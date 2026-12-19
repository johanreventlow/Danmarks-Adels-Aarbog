# #731: uenighed om sted mellem udgaver — personside og kort

Dato 2026-12-19 · issue #731 (udvidet) · bygger på #687 (PR #730). Web og mobil samtidig. Ingen databaseændring.

Status: udkast, afventer projektejerens godkendelse og spec-review.

## Hvorfor

Sophie Pauline Schjær (819 = 1668) døde 12. juli 1924 ifølge begge udgaver. DAA 1939 skriver »paa Etelsen«, DAA 2018-20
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

1. Pr. kanonisk person og begivenhedstype: har den kanoniske post et faktum med et gyldigt sted, bruges kun dens fakta.
   Ellers bruges de ældre posters som i dag. Gyldigt sted = navn og ikke typen `relativ_henvisning`.
2. **Mangler den nyeste udgaves sted et punkt, vises den ældres ikke i stedet.** Ellers ville kortet vise et sted, den
   nyeste udgave ikke nævner (317: Kiel mod Haderslev). Det rammer 4 begivenheder (39, 292, 317, 912); de får et punkt
   ved at placere stedet i kortredaktøren.
3. Flere fakta af samme type i den nyeste udgave bevares alle (bisat ét sted, senere flyttet).
4. **Vielser:** har samme kanoniske ægtepar flere familier, vælges familien fra de kanoniske poster efter samme regel.
   `unions` er allerede omskrevet til kanoniske id'er, når `buildGeo` får dem, så `collapseSameAs` skal give en mængde
   `aeldreFamilier` videre: familier med mindst ét alias som part, når samme par også har en familie med kun kanoniske
   parter. Uden mængden er output uændret.
5. Forudsætning som 24/11: den kanoniske post er den nyeste udgave.
6. Kortet følger altid den nyeste udgave, også når læseren har valgt en ældre udgave på personsiden.

## Design 2: personsiden (`packages/core/src/editionFacts.ts`)

1. **Linjen viser altid den valgte udgaves eget sted.** Andre udgavers sted må kun udfylde et tomt sted, når de er enige
   om ét sted.
2. **Ny note, når værdien er ens, men stedet modsiger:** »DAA 1939 har samme dato, men skriver: Etelsen« (ved typer uden
   dato: »DAA 1939 skriver stedet: …«). Den vises som de øvrige uenigheder. `enig` sættes da ikke.
3. **Er værdien også forskellig,** får den eksisterende note stedet med: »DAA 1939 skriver: 1700 · Tønningen«.
4. **Har den anden udgave kun et sted** (237, 681): »DAA 1939 skriver stedet: Herstorf«. Omvendt, når læseren har valgt
   udgaven med kun stedet, vises stedet som linjens værdi og den anden udgave som note.
5. **Modsigelse** = forskelligt `stedId`, og ingen af disse gælder:
   - det ene sted ligger under det andet (`parent_id`, alle led);
   - det ene navn står som hele ord i det andet, uden forskel på store og små bogstaver (Husum/Husum Slot,
     Selent/Selent Kirke).
   I de tilfælde vises den valgte udgaves eget navn uden note.
6. Markerede og dæmpede poster giver aldrig en stednote (som #687).
7. Klienterne henter også `parent_id` (kæden) til `stedForFakta`; samme select-streng i web og mobil.

## Data ved siden af koden

Dobbelte steder vises ellers som uenighed. De lægges sammen i Redaktion → Steder af projektejeren, efter at bogens tekst
og kortpunktet er tjekket. Kandidater: 804→252 Ørum Kirkegård, 771→333 Horslunde Kirkegård, 868/38 Egernførde,
729/47 Egernførde Kirke, 747/87 Satjewitz, 884/701 Saxtorf, 744/79 Drakenburg, 755/107 Schmoeler Hof,
756/108 Preetz Bykirke. En fuld liste laves sammen med koden.

## Ikke med

- Vielsens sted i personsidens familieblok.
- Automatisk afgørelse af, hvilken udgave der har ret.
- Sammenligning af begravelse mod bisættelse på tværs af udgaver.

## Færdigbevis

- Kernetests (opdigtede data) for hver regel ovenfor, herunder: ældre sted udelades på kortet; nyeste uden sted falder
  tilbage; nyeste uden punkt giver intet punkt; to bisættelser i nyeste bevares; vielse i to udgaver giver ét punkt;
  ens dato med andet sted giver note og eget sted; over-/underordnet sted giver ingen note.
- Paritetsblok for select-strengen. Core, web, mobil, `tsc --noEmit`, web build og e2e grønne.
- Preview: 819 viser »12. juli 1924 · Frederiksberg« med noten om Etelsen og ét dødssted i Livsrejse. Desuden 320, 414,
  237 og 287.
- Antal kortpunkter før og efter, så intet andet forsvinder.
- B1 skrives i `docs/decisions.md` i samme PR.
