# Redaktionen, etape 1: tillid — design

Dato: 2026-12-20 · Status: godkendt af projektejeren 2026-12-20 · Samle-issue: #552

## Hvorfor

Redaktionen på web skal være en bærende del af produktet. En gennemgang den 20/12 viste, at redaktøren i dag ikke kan
stole på tre grundlæggende ting: at »Gem« gemmer, at sletning er sikker, og at historikken viser, hvad der er sket.

Projektejeren har valgt (20/12):

- **Vej B:** redaktionen bygges om efter læserens sider, i fem etaper. Etape 1 er tillid.
- **»Gem« gemmer med det samme**, med »Fortryd« i kvitteringen. Sletning spørger altid først.

Opgaven dækker mål A (ret og supplér) og E (spor og fortryd) i #552.

## Mål

1. Trykker redaktøren »Gem«, er ændringen gemt, eller der står en fejl, og det indtastede er der stadig.
2. Et enkelt udsagn fra bogen kan ikke slettes fra redaktionen, heller ikke ved et embede eller ejerforhold. Sletning af
   en hel person er en særskilt, bekræftet handling med egen liste og fortrydelse og ændres ikke her.
3. Alt, hvad der ændres ved en post, står i postens historik i almindeligt dansk, også ændringer fra før denne etape.
4. »Fortryd« findes i kvitteringen og i historikken, og den ruller aldrig mere tilbage, end redaktøren kan se.

## Ikke med

- Formular til at rette embeder, ejerliste på godset, sted ved oplysningen (etape 3-4).
- Links fra læsersiderne og ny rækkefølge på personen (etape 2). Forside og søgning (etape 5).
- At skjule et forkert embede for læserne uden at slette det. Læserne henter `relation` direkte uden at se på
  konklusionens status, så det kræver ændringer i web, mobil og RLS. Det hører til etape 4.
- Omlægning af genimportens arbejdskøer og 1939-dialogerne.
- Forslag fra medlemmer. `red_suggest` røres ikke.

Det må etape 1 ikke føre til: at en rettelse bliver tungere end i dag, eller at historikken viser en knap, der ændrer
andre poster uden varsel.

## Udgangspunkt (målt 20/12 i kode og prod)

- 14 steder i `schema.sql` åbner ændringssæt uden subjekt (`begin_change_set(…, NULL, NULL)`). `hist_for_subjekt` finder
  kun sæt med subjekt. Af 132 sæt fra syv fakta- og relationsfunktioner mangler 105 subjekt.
- Alle disse sæt har hændelser i `change_event` (21.501 rækker, 18 MB), så subjektet kan udledes.
- Resuméerne er ulæselige: »Rettede oplysning 8498«.
- `red_slet_relation` sletter påstande, konklusion og citationer uden at se på `uforanderlig`. `red_slet_oplysning`
  afviser det samme for fakta. Alle 798 ejerforhold, 506 embeder og 34 begivenheder på personer har mindst én
  uforanderlig påstand. Ét ejerforhold er slettet på den måde; de øvrige 16 sletninger var billedkoblinger.
- Web starter med `dryRun = true` ved hver indlæsning. `gemOplysning` lukker formularen, også når intet blev gemt.
- Hver skrivning åbner et vindue med RPC-navn og JSON, som skal lukkes.
- Kun få handlinger spørger først (fjern part, samme person, afdød, permanent sletning, flet, nedtagning af tekst).

## Veje, der blev overvejet

| Spørgsmål | Valgt | Fravalgt og hvorfor |
|---|---|---|
| Historikkens huller | **Udled posten fra `change_event`, når historikken læses.** Dækker også gamle sæt og viser et ejerforhold både på person og gods | Ret de 14 kald og efterudfyld: rammer kun ét subjekt pr. sæt og ændrer 14 funktioner. Koblingstabel: ny tabel, der skal klassificeres i 7b L0 og holdes ved lige |
| Beskyttelse af bogens ord | **Afvis i databasen; skjul krydset i klienten** | Kun i klienten: mobil og scripts kan stadig slette |
| Gem | **Med det samme + »Fortryd«** (projektejerens valg) | Før/efter-visning med ekstra klik |

## Design

### 1. Historik: ny læsefunktion

`public.red_historik(p_type text, p_id bigint, p_foer_id bigint DEFAULT NULL, p_limit int DEFAULT 50) RETURNS jsonb`

- Kun `redaktion`; `SECURITY DEFINER`, `STABLE`, fast `search_path`. `p_limit` uden for 1-200 afvises med `22023`.
  `p_type` er en af: person, estate, family, organisation, place, source, coat_of_arms, media, lineage, slaegt.
- Returnerer sæt i faldende id-orden. `p_foer_id` henter de næste.
- Et sæt hører til posten, når sættets eget subjekt er posten, **eller** mindst én hændelse vedrører posten:

| `change_event.tabel` | Vedrører |
|---|---|
| postens egen tabel | `row_pk.id` |
| fact, narrative, story | rækkens `subjekt_type/subjekt_id` |
| fact (`sted_id`), estate (`sted_id`, `godssted_id`) | desuden stedet, både før og efter |
| place_navneform, fact_stedform | stedet; for fact_stedform også faktaets subjekt |
| haendelse | den levende rækkes subjekt, ellers sættets eget (subjektet er `skip_cols` og står ikke i `foer`/`efter`) |
| relation | både subjekt og objekt |
| family_member | personen og familien |
| assertion, conclusion, note | målet: faktaets subjekt eller relationens to ender |
| citation | via påstanden til målet |
| person_external_id, person_*_membership | personen |

  Mål, der er slettet siden, findes i `change_event` (rækkens `foer`/`efter`). Tabeller uden for listen tæller ikke med. Rækker slettet
  uden for et ændringssæt er aldrig logget og kan ikke vises.
- Værdier læses fra både `foer` og `efter`, så en flytning findes begge steder. Person-id'er er rå; en
  samme-person-kobling vises på begge ender. Et sted viser som i dag også historikken for godserne på stedet.
- **Fritekst vises ikke.** Biografier, minihistorier (også titlen), noter, kildecitater og datoers rå tekst (`date_raw`,
  `periode_raw`) gives kun som »tekst ændret«. Datoer vises ud fra de strukturerede grænser og kvalifikatoren.
  Gamle udgaver kan nævne en person, der siden er slettet helt, og den fulde sletning rydder ikke andres gamle tekster i
  `change_event`. `foer`/`efter` gives kun for en fast feltliste pr. tabel: strukturerede datoer, navn, titel, køn, synlighed, status, rolle, periode,
  sikkerhed, rækkefølge, sted og koordinater. Navnet på en modpart slås op i den levende post; findes den ikke, står der
  »en slettet post«.
- En fortrydelse (`reverterer_id`) følger det sæt, den fortrød, også når den selv mangler subjekt.
- Hvert sæt returneres med: id, tidspunkt, aktørnavn, operation, `reverteret_af`, `reverterer_id`,
  `antal_poster` (forskellige poster af typerne person, gods, sted, organisation og medie, som sættet vedrører) og
  `poster`: alle disse poster (type, id og nuværende navn, uden fritekst), og
  `linjer`: højst 10 ændringer **for den valgte post** som `{slags, felt, foer, efter}` plus `antal_linjer`.
  `felt` er faktatypen, rollen eller kolonnen. `foer`/`efter` er visningsværdier (strukturerede datoer, navn på modpart),
  ikke id'er.
- Funktionen ændrer ingen data. `hist_for_subjekt` og `hist_for_subjekter` består, så mobilen virker uændret.
- **Krav:** højst 1 sekund i prod for personen med flest hændelser. Kan det ikke nås uden, tilføjes udtryksindekser
  på `change_event`; det måles på en prod-tro kopi før deploy.

Teksten sættes sammen i `packages/core` (`historikTekst`), så web og senere mobil siger det samme:
»Rettede dødsår: 1760 → 1761«, »Slettede ejerforhold: Eksempelgård, ejer«. Kendes operationen ikke, står der »Ændring
af <slags>«. Databasens gemte resumé hverken returneres eller vises: efter en fuld personsletning kan det stadig bære personens
navn i et blandet sæt. Rå id'er vises aldrig i hovedlinjen.

Historikpanelet på web skifter til `red_historik` for person, gods og sted og kommer også på familie, slægt/linje, våben
og billede. Personens publiceringshistorik for tekster flettes ind i `red_historik`, **før** siden skæres til, med én fælles
cursor, der også dækker publiceringer uden generisk sæt. De gives uden biografitekst (»Tekst publiceret«), men med de
id'er, deres egen fortrydelsesvej kræver. Web kalder ikke længere publiceringshistorikken særskilt.
Tidskravet gælder hele den flettede første side.

### 2. Hvornår »Fortryd« vises

»Fortryd« vises kun, når alle fire er opfyldt:

1. sættet er ikke selv en fortrydelse og ikke allerede fortrudt;
2. operationen står på en fast liste i `packages/core` over handlinger, som redaktionen selv kan udføre på én post;
3. hele sættets hændelser passer til handlingen. Operationsnavnet er ikke nok: `steder` dækker både en navnerettelse og
   en sammenlægning. `red_historik` returnerer derfor `handling`, udledt af operation og samtlige hændelser i sættet, og
   listen i punkt 2 bruger den. Kan handlingen ikke udledes entydigt, vises ingen knap;
4. tekstpubliceringer bruger deres egen vej.

Vedrører sættet mere end den valgte post, viser en dialog først **alle** berørte poster (de første 10 direkte, resten kan foldes ud i dialogen), fx ved sammenlagte steder og familier. Ved en samme-person-kobling siger dialogen, at synligheden af de andre
poster i gruppen kan ændre sig. Det gælder også fra kvitteringen. Udskiftning af en billedfil får ingen »Fortryd«, fordi
miniaturerne ikke følger med tilbage; der står »Erstat filen igen«.

Ellers står der »Samlet ændring af N poster. Kan ikke fortrydes herfra.« Det gælder fx importer, ceremonier
og personsletning (som har sin egen liste). Grunden er, at en fortrydelse altid ruller hele sættet
tilbage. `red_fortryd_change_set` ændres ikke.

**Publicering er undtagelsen** (beslutning D7, 22/11: kan fortrydes med ét klik). »Publicér personer« og »Publicér
udgave« får »Fortryd« i kvitteringen og i historikken, og dialogen siger, hvor mange personer der
sættes tilbage til ikke-publiceret, talt i sættets hændelser.
`red_publicer_udgave` får fremover kilden som subjekt, og fanen Historik under »Sammenlign udgaver« viser kildens
publiceringer. Der ligger ingen gamle udgavepubliceringer i prod, som skal efterudfyldes.

Konflikt (»nyere ændring rører samme data«) giver som i dag et tydeligt valg. Tvang vælges aldrig automatisk, og aldrig
direkte fra kvitteringen; den henviser til historikken.

### 3. Bogens ord kan ikke slettes

`red_slet_relation` afviser med `RELATION_BOGENS_UDSAGN`, når

- relationen går fra en person til en organisation, et gods eller en historisk begivenhed, eller fra et gods til et gods,
  **og**
- relationen har mindst én påstand, hvor `uforanderlig IS NOT FALSE`.

Tjekket ligger efter begge de eksisterende `prelock`-grene og før `_delete_relation_evidence`; rolle, typer og påstande
læses igen under låsen (`FOR UPDATE`, så en ny påstand ikke kan komme ind imens). Den nuværende låserækkefølge, som
`db-verify.sql` og identitetstestene vogter, ændres ikke. Billedkoblinger (også billede af et gods) og
samme-person-koblinger er ikke berørt, og `_delete_relation_evidence` ændres ikke.

Et ejerforhold, som redaktøren selv har tilføjet med kilde, har også en uforanderlig påstand. Det fjernes ved at fortryde
oprettelsen i historikken. Er det rettet siden, skal rettelsen fortrydes først; afvisningen siger det i klar tekst og
viser »Se historik«. Tilføjelser helt uden påstand (dagens »+ Tilføj hverv«) kan stadig slettes.

I redaktionen vises intet kryds ved en beskyttet række. Der står »Fra bogen« med forklaringen: »Bogens udsagn slettes
ikke. Er det læst forkert, rettes det.« Databasens afvisning oversættes til samme tekst.

**Konsekvens:** indtil etape 3-4 kan et forkert udlæst embede hverken slettes eller rettes på skærmen. Det rettes som
hidtil med Claude i en særskilt, godkendt kørsel. Oprydninger, der i dag bruger `red_slet_relation` på sådanne rækker,
skal bruge deres egen gennemgåede vej.

### 4. Gem, kvittering og øvetilstand

- `dryRun` starter som `false` for rollen `redaktion` og huskes ikke mellem indlæsninger. For alle andre roller er
  adfærden uændret.
- Kontakten hedder »Øvetilstand«. Er den til, står der et bånd øverst på alle sider i redaktionen:
  »Øvetilstand: intet bliver gemt«, med knappen »Slå fra«.
- **Lykkes en skrivning:** en kvittering nederst, fx »Dødsår rettet · Fortryd · Se historik«. Den læses op af
  skærmlæsere (`role="status"`), kan lukkes, og bliver stående, til den lukkes eller næste skrivning sker.
- **Fejler en skrivning:** fejlen står ved formularen, hvor formularen findes, ellers i et vindue. Formularen og det
  indtastede bliver.
- **I øvetilstand:** formularen bliver åben, og der står »Øvetilstand: ville rette dødsår til 1761. Intet er gemt.«
- RPC-navn og JSON vises kun under »Teknisk«, som er foldet sammen.
- Teksterne laves af ét sted i web: en funktion fra `Change` til dansk, med dækning for alle `art`-værdier (TypeScript
  skal fejle, hvis en ny mangler).
- **»Fortryd« i kvitteringen** skal ramme netop den ændring, der lige er gemt. Der gættes ikke ud fra tid, id eller
  operation, for en anden fane kan gemme imens. Klienten laver en tilfældig nøgle (uuid) pr. handling og sender den som
  headeren `x-daa-handling` på handlingens skrivekald. `begin_change_set` gemmer den i en ny kolonne
  `change_set.handling_noegle`, når sættet oprettes; et aktivt sæt, der genbruges, beholder sin nøgle (en tom, ugyldig eller manglende værdi bliver NULL og stopper aldrig en skrivning). Skrivere, der
  opretter ændringssæt uden om `begin_change_set`, gør det samme eller giver ingen »Fortryd«.
- Ny læsefunktion `red_min_handling(p_noegle uuid) RETURNS jsonb` giver egne sæt med nøglen, i samme form som
  `red_historik`. Nøglen laves én gang pr. brugerhandling,
  og der slås først op efter handlingens sidste vellykkede kald. Præcis ét sæt, der dækker hele handlingen og opfylder
  afsnit 2, giver »Fortryd«; en historie, der gemmer tekst og kilder i to sæt, gør altså ikke. Ellers vises »Se historik«. Et opslag, der
  fejler, gør aldrig en gemt ændring til en fejl.
- Kortredaktørens egen kvittering (`StedPlacering`), der i dag sammenligner historikken før og efter, erstattes i PR 3.

### 5. Spørg først

Disse handlinger spørger, før de udføres, med en dialog, der siger, hvad der sker, og om det kan fortrydes:

| Handling | Besked i praksis |
|---|---|
| Slet egen oplysning | Værdi og kilde vises |
| Fjern embede eller gods uden bogens udsagn | Navn, rolle og periode vises |
| Fjern barn fra familie | Barnet og forældrene vises |
| Fjern samme-person-kobling | Begge poster vises |
| Fjern billede fra en post, fjern billede | Om billedet bruges andre steder |
| Tilbagetræk markering eller mediefaktum | Hvad læseren så før |
| Gør person privat/offentlig | Hvad læserne kan se bagefter |
| Publicér personer eller udgave | Antal valgte, og at familiemedlemmer, der ikke er publiceret, følger med. Kvitteringen viser det faktiske antal »publiceret«; personer, der er skjult af privatlivsregler, forbliver skjult |
| Erstat billedfil | At billedet skiftes alle steder, og at det ikke kan fortrydes |
| Publicér eller skjul minihistorie | Hvad læserne kan se bagefter |
| Kassér en tekstkladde | At teksten går tabt |

Dialoger, der findes i dag, bliver og får samme udseende. Almindelige rettelser, tilføjelser, rækkefølge, sikkerhed og
»Gør til konklusion« spørger ikke. Der bruges én fælles dialog med rigtige knapper: fokus starter på »Annullér«, Escape
lukker, og fokus går tilbage til knappen. Under en igangværende skrivning kan samme knap ikke sende igen.

### 6. Ugemte ændringer

En åben formular med ændringer melder sig som ugemt. Skifter redaktøren post eller menupunkt, går til websiden, logger ud,
bruger browserens tilbageknap eller lukker fanen, kommer »Du har ugemte ændringer« med »Bliv« og »Forlad uden at gemme«.
Ved lukning af fanen bruges browserens egen dialog.
Vagten ligger før redaktionens valg af post skifter, ikke kun i `navigate()`. Routeren (`web/src/router.ts`) får et
indeks i `history.state`, så »Bliv« efter tilbageknappen kan gendanne adressen. Gælder oplysnings-, tekst-, familie-, gods-, sted- og
billedformularer og historier. Vagten gælder også, når en formular nulstilles uden navigation: en fortrudt publicering af
én kildepost må ikke kassere kladder i de andre.

## Rækkefølge og leverancer

1. **PR 1 — web, ingen databaseændring.** Afsnit 5 og 6, formularen bliver åben i øvetilstand, intet kryds ved bogens
   udsagn, almindelige tekster i stedet for RPC-vinduet. Øvetilstand er stadig til som standard.
   Om en række bygger på bogens udsagn, slås op i `assertion` (redaktøren har læseadgang); fejler opslaget, vises intet
   kryds. Dialogerne lover ikke »kan fortrydes i historikken«, før PR 3.
2. **PR 2 — database.** `red_historik`, `red_min_handling`, `change_set.handling_noegle` og spærringen i `red_slet_relation`, samt subjekt på
   `red_publicer_udgave`. Én navngiven
   blok i `db-migrations.sql`. I kø efter eller samlet med #725/#732 og #757; projektejeren godkender prod-kørslen.
3. **PR 3 — web.** Nyt historikpanel, »Fortryd« i kvitteringen, og øvetilstand fra som standard. Merges først, når PR 2
   er i prod.

PR 1 fjerner risikoen for at miste arbejde eller slette bogens ord på web straks, uden at vente på databasen.

**Tilbagerulning:** PR 1 og 3 rulles tilbage ved at gendanne forrige webudgave. PR 2 tilføjer to læsefunktioner, én
kolonne, der kan stå tom, og én afvisning; de gamle kroppe af `red_slet_relation`, `red_publicer_udgave` og
`begin_change_set` gemmes i tilbagerulningsfilen.

**Mobil:** følger i issue. Mobilen får spærringen via databasen og skal oversætte fejlkoden i PR 2. Nyt historikpanel
og øvetilstand som på web følger senere; mobilens kontakt er uændret i etape 1.

## Sikkerhed og persondata

- Historikken rummer oplysninger om levende. Begge nye funktioner er kun for rollen `redaktion` og får kun
  `EXECUTE` til `authenticated`. Anon og medlemmer afvises, og det testes.
- Funktionerne føjes til de tre lister for `red_*` (`db-rls.sql`, `db-verify.sql`, ACL-blokken i `db-migrations.sql`).
- Sletter man en person helt, må `red_historik` ikke vise rester af personen via andres historik. Testen for fuld
  sletning udvides med det opslag, også for et blandet sæt med navnet i resuméet.
- Ingen nye tabeller og ingen nye skrivninger til `change_event`. Den nye kolonne klassificeres i personsletningens
  kolonneliste (en tilfældig nøgle uden persondata). Den udelades af 7b's efterbillede, så kontrollen af tidligere loggede
  sæt ikke ændrer sig; det prøves med en kvittering fra før migrationen.
- At fuld personsletning ikke rydder navnet i andres gamle tekster i `change_event`, findes allerede i dag. Det rettes
  ikke her, men skrives i #397 som særskilt punkt.

## Test og færdigbevis

- **Database:** ét sæt fra hver af de 14 funktioner findes på den rette post; et ejerforhold findes på både person og
  gods; slettede fakta og relationer findes; fortrydelser følger med; et samlet sæt giver korrekt `antal_poster`;
  grænser og roller afvises; spærringen afviser bogens udsagn og tillader billeder, samme-person og rækker uden påstand;
  oprettelse af et ejerforhold kan fortrydes trods spærringen.
  `test-kort-perioder.sql` (7c) og `test-godser-fase1.sql` (f) sletter i dag et sådant ejerforhold med
  `red_slet_relation` og får en anden vej til samme kontrol. To samtidige forløb (sletning mod ny påstand) prøves i begge rækkefølger.
  To faner, der gemmer samtidig, hvor den ene intet ændrer, giver aldrig »Fortryd« på den andens sæt. En gammel
  historietitel med en slettet persons navn vises ikke. Opgraderingstest fra prods commit.
- **Web (vitest):** gemt/fejlet/øvetilstand for hver formular; fortryd-reglerne; alle `art` har dansk tekst; hver
  handling i afsnit 5 spørger; ugemte ændringer ved hvert udgangspunkt.
- **Paritet:** de to nye kald tilføjes og `hist_for_subjekt` omklassificeres i `paritet.test.ts` i PR 3.
- **Web (Playwright, ny):** åbn person → ret dødsår → kvittering → fortryd; slet egen oplysning → spørg → annullér;
  forlad med ugemt. Supabase er mocket som i de øvrige e2e-tests.
- **Prod efter PR 2:** kun læsning: alle 105 sæt uden subjekt kan findes på mindst én post, og tidskravet er målt.
- **Projektejerens prøve efter PR 3:** ret én oplysning, find den i historikken, og fortryd den.

## Overladt til udvikleren

Filopdeling (nye dele lægges uden for `Redaktion.tsx`), farver og placering inden for designsystemet, SQL-form og
eventuelle indekser, ordlyd af de enkelte tekster inden for tonen her.
