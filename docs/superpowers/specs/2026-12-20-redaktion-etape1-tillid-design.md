# Redaktionen, etape 1: tillid — design

Dato: 2026-12-20 · Status: godkendt af projektejeren 2026-12-20; tillæg om redaktionens egne udsagn (afsnit 3b) besluttet 2026-12-20 · Samle-issue: #552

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

- 22 kald i `schema.sql` åbner ændringssæt uden subjekt (`begin_change_set(…, NULL, NULL)` eller uden subjektargumenter), og 3 med type men uden id (optalt på main efter #732; gennemgangen 20/12 fandt 14). `red_historik` udleder posten for alle på nær `red_apply_reimport_import_reverse`, hvis sæt hverken har hændelser eller subjekt. `hist_for_subjekt` finder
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
  `change_event`. Derfor vises en navne- eller titeltekst kun, når netop den tekst stadig står i en levende række (og en
  faktatype eller rolle kun, når ordet er kendt); prisen er, at den gamle ordlyd af en slettet eller stavefejlsrettet
  titel, og det gamle navn på en omdøbt eller slettet post, ikke vises i historikken. `foer`/`efter` gives kun for en fast feltliste pr. tabel: strukturerede datoer, navn, titel, køn, synlighed, status, rolle, periode,
  sikkerhed, rækkefølge, sted og koordinater. Navnet på en modpart slås op i den levende post; findes den ikke, står der
  »en slettet post«.
- En fortrydelse (`reverterer_id`) følger det sæt, den fortrød, også når den selv mangler subjekt.
- Hvert sæt returneres med: id, tidspunkt, aktørnavn, operation, `reverteret_af`, `reverterer_id`,
  `antal_poster` (forskellige poster af typerne person, gods, sted, organisation og medie, som sættet vedrører) og
  `poster`: disse poster (type, id og nuværende navn, uden fritekst); alle, når sættet har en handling, ellers de 10 første, og
  `linjer`: højst 10 ændringer **for den valgte post** som `{slags, op, om, modpart, felt, foer, efter}` plus `antal_linjer` (`om` = oplysningens type eller forholdets rolle, `modpart` = den anden ende).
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
   en sammenlægning. `red_historik` returnerer derfor `handling`, udledt af operation og samtlige hændelser i sættet, også hvor mange rækker det rører (en ceremoni, der kalder samme funktion for mange poster i ét sæt, får ingen handling), og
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
- relationen har mindst én påstand, hvor `uforanderlig IS NOT FALSE`, som er bogens (afsnit 3b).

Tjekket ligger efter begge de eksisterende `prelock`-grene og før `_delete_relation_evidence`; rolle, typer og påstande
læses igen under låsen (`FOR UPDATE`, så en ny påstand ikke kan komme ind imens). Den nuværende låserækkefølge, som
`db-verify.sql` og identitetstestene vogter, ændres ikke. Billedkoblinger (også billede af et gods) og
samme-person-koblinger er ikke berørt, og `_delete_relation_evidence` ændres ikke.

Spærringen gælder kun **bogens** udsagn. En relation, hvis uforanderlige påstande alle er redaktionens egne (afsnit 3b),
kan trækkes tilbage. Tilføjelser helt uden påstand (dagens »+ Tilføj hverv«) kan stadig slettes.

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
| Træk redaktionens eget ejerforhold tilbage (3b, PR 3) | Gods, rolle, periode og kilde; at det kan fortrydes under Historik |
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

### 3b. Redaktionens egne udsagn kan trækkes tilbage (besluttet 2026-12-20)

Projektejeren har besluttet: et ejerforhold, som redaktionen selv har tilføjet med kilde, kan trækkes tilbage fra
personsiden. Bogens udsagn forbliver spærret.

**Problemet.** `red_tilfoej_ejerforhold` gemmer sin påstand med `uforanderlig = true`, ligesom importen. Påstanden er et
kildeudsagn og skal forblive uforanderlig (invariant 1), men databasen kan derfor ikke skelne den fra bogens. Web viser
den i dag som »Fra bogen« uden kryds.

**Oprindelse udledes af loggen.** En uforanderlig påstand på en relation er **redaktionens**, når dens oprettelse står i
`change_event` (`tabel = 'assertion'`, INSERT) i et sæt med operationen `red_tilfoej_ejerforhold`, **og** relationens
egen oprettelse (`tabel = 'relation'`, INSERT) står i samme sæt. Det andet krav lukker for, at en bogpåstand regnes for
redaktionens, fordi en anden skriver genbruger et aktivt sæt i samme transaktion. Det tredje krav er, at samme sæt også
indsætter relationens konklusion med `blaastemplet_af = 'Redaktør (ejerforhold)'`, som kun `red_tilfoej_ejerforhold`
skriver, så en kopi, der genbruger sættet i samme transaktion, forbliver bogens. Alt andet er **bogens**: importen
logger intet, 7b's skrivere logger under egne navne, og `red_kopier_ejerforhold` og `red_hoerer_under` gengiver bogens
udsagn (46 kopier og 12 »hører under« fra godsernes fase 1 bygger på bogens citat) og forbliver derfor spærret;
en fejlagtig kopi fjernes som hidtil ved at fortryde dens oprettelse. Beslutningen gælder kun ejerforhold, redaktionen
selv har tilføjet. En påstand uden fundet oprettelse regnes altid som bogens, så fejl går mod
beskyttelse. En fortrydelse genindsætter uden nye hændelser; den oprindelige oprettelse består, så en genskabt
relation bevarer sin oprindelse. Flaget `uforanderlig` og dets vagter ændres ikke.

- `private.relation_oprindelse(p_relation_id bigint) RETURNS text`: `'bog'`, hvis mindst én påstand med
  `uforanderlig IS NOT FALSE` er bogens; `'redaktion'`, hvis der er sådanne påstande, og alle er redaktionens; `'ingen'`
  uden sådanne påstande. Spærrings-tjekket i `red_slet_relation` kalder hjælperen og nævner hverken `begin_change_set`
  eller `prelock_identity_relation_delete` (regex-vagterne i `db-verify.sql` tæller dem).
- `red_slet_relation` afviser `RELATION_BOGENS_UDSAGN` (afsnit 3) kun ved `'bog'`. Afgørelsen træffes under låsen.
- Ny læsefunktion `public.red_relation_oprindelse(p_relation_ids bigint[]) RETURNS TABLE(relation_id bigint,
  oprindelse text)`: kun `redaktion`, `STABLE`, `SECURITY DEFINER`, fast `search_path`; afviser over 500 id'er med
  `22023`; ukendte id'er udelades. De tre lister for `red_*` gælder.
- Klienterne bruger den i PR 3 (web) og mobilens issue: rækken viser »Tilføjet af redaktionen · <kilde, side>« og
  »Træk tilbage«, der spørger først (afsnit 5) og kan fortrydes under Historik. Bogens rækker er uændrede.
- Kræver opslaget et indeks på `change_event`, tilføjes det; det måles på en prod-tro kopi.

**Invariant 1.** Påstanden overskrives aldrig. At trække hele udsagnet tilbage sletter relationen med dens påstande i ét
logget, fortrydeligt sæt; det er ikke en rettelse af en påstand. `red_slet_oplysning` afviser fortsat at fjerne en
uforanderlig påstand under en relation, der bliver stående. Undtagelsen skrives i `docs/decisions.md` og i invariant 1 i
`CLAUDE.md`.

**Kendt rest.** Der er ingen unik-begrænsning på relationer: trækkes et ejerforhold tilbage, tilføjes igen og fortrydes
tilbagetrækningen, står det to gange. Det testes; det rettes ved at trække det ene tilbage.

**Test.** Et ejerforhold fra `red_tilfoej_ejerforhold` kan slettes, genskabes ved fortrydelse og er stadig redaktionens
bagefter; kopier og `hører under` er bogens; en bogpåstand indsat i et genbrugt sæt gør relationen til bogens; en importeret påstand på samme relation gør den til bogens; en påstand
uden logget oprettelse er bogens; en 7b-påstand er bogens; anon og medlemmer afvises af læsefunktionen; grænsen på 500.

### 3c. Mindre tilføjelser til PR 2 (besluttet 2026-12-20)

- **Versionsvagt på sted og gods.** To redaktører kan i dag overskrive hinandens punkt eller godsnavn uden varsel
  (`red_placer_sted` og `red_saet_estate` har ingen vagt). Begge får en valgfri parameter for den forventede tilstand,
  bestående af de forventede gamle værdier: for sted `p_forventet_lat`, `p_forventet_lon`, `p_forventet_sikkerhed`,
  `p_forventet_qid`; for gods `p_forventet_navn`, `p_forventet_slags`. Koordinater sammenlignes med tolerance 1e-9,
  fordi prod udskriver double med `extra_float_digits = 0`. Afviger tilstanden, afvises med `STED_AENDRET_IMENS` eller
  `GODS_AENDRET_IMENS` (`PT409`, dvs. HTTP 409; ikke `40001`, som PostgREST før 16.0 selv genkører i det uendelige). Forventet slags uden forventet navn afvises (`GODS_FORVENTNING_MODSTRIDENDE`, `22023`). Parametrene har standardværdi NULL og betyder da »ingen kontrol«, så web og
  ceremonier virker som i dag; web sender dem i PR 3. `red_placer_sted` får desuden `p_forventet_tom boolean DEFAULT false`:
  `true` betyder, at stedet forventes uden punkt, sikkerhed og QID, ellers afvises med `STED_AENDRET_IMENS`, så også
  placeringen af et uplaceret sted kan vogtes (projektejeren kan fravælge den). Den gamle signatur DROP'es i samme blok (ellers ser PostgREST to
  kandidater), og alle pins i `db-rls.sql` og `db-verify.sql` opdateres (de pensionerede opgraderingstests røres ikke); mobilen kalder
  ingen af dem.
- **Fortrydelse af et fjernet kortpunkt** får en databasetest (i dag prøves kun flytning).
- `handling_noegle` er ikke afledt og hører ikke til 7b's projektion (intet sammenligner `change_set`'s efterbillede);
  den står i personsletningens undtagelser.

## Rækkefølge og leverancer

1. **PR 1 — web, ingen databaseændring.** Afsnit 5 og 6, formularen bliver åben i øvetilstand, intet kryds ved bogens
   udsagn, almindelige tekster i stedet for RPC-vinduet. Øvetilstand er stadig til som standard.
   Om en række bygger på bogens udsagn, slås op i `assertion` (redaktøren har læseadgang); fejler opslaget, vises intet
   kryds. Dialogerne lover ikke »kan fortrydes i historikken«, før PR 3.
2. **PR 2 — database.** `red_historik`, `red_min_handling`, `change_set.handling_noegle` og spærringen i `red_slet_relation`, samt subjekt på
   `red_publicer_udgave`, `red_relation_oprindelse` (3b) og tilføjelserne i 3c. Én navngiven
   blok i `db-migrations.sql`. I kø efter eller samlet med #725/#732 og #757; projektejeren godkender prod-kørslen.
3. **PR 3 — web.** Nyt historikpanel, »Fortryd« i kvitteringen, og øvetilstand fra som standard. Merges først, når PR 2
   er i prod.

PR 1 fjerner risikoen for at miste arbejde eller slette bogens ord på web straks, uden at vente på databasen.

**Tilbagerulning:** PR 1 og 3 rulles tilbage ved at gendanne forrige webudgave. PR 2 tilføjer 17 nye
funktioner (3 læsefunktioner for klienterne og 14 private hjælpere), én kolonne, der kan stå tom, og én afvisning, og
erstatter syv: `red_slet_relation`, `red_publicer_udgave`, `begin_change_set`, `red_placer_sted`, `red_saet_estate`,
`red_sammenlaeg_estate` og `private.person_purge_undtagelser`. Tilbagerulningsfilen
[`2026-12-21-redaktion-etape1-ddl-fortryd.sql`](../../runbooks/2026-12-21-redaktion-etape1-ddl-fortryd.sql) fjerner de nye
og gendanner de gamle kroppe med gamle signaturer og grants.

**Mobil:** følger i issue. Mobilen får spærringen via databasen og skal oversætte fejlkoden i PR 2. Nyt historikpanel
og øvetilstand som på web følger senere; mobilens kontakt er uændret i etape 1.

## Sikkerhed og persondata

- Historikken rummer oplysninger om levende. De nye læsefunktioner er kun for rollen `redaktion` og får kun
  `EXECUTE` til `authenticated`. Anon og medlemmer afvises, og det testes.
- Funktionerne føjes til de tre lister for `red_*` (`db-rls.sql`, `db-verify.sql`, ACL-blokken i `db-migrations.sql`).
- Sletter man en person helt, må `red_historik` ikke vise rester af personen via andres historik. Testen for fuld
  sletning udvides med det opslag, også for et blandet sæt med navnet i resuméet.
- Ingen nye tabeller og ingen nye skrivninger til `change_event`. Den nye kolonne klassificeres i personsletningens
  kolonneliste (en tilfældig nøgle uden persondata) og hører ikke til 7b's projektion (afsnit 3c).
- At fuld personsletning ikke rydder navnet i andres gamle tekster i `change_event`, findes allerede i dag. Det rettes
  ikke her, men skrives i #397 som særskilt punkt.

## Test og færdigbevis

- **Database:** ét sæt fra hver af 24 af de 25 kaldesteder uden subjekt eller id findes på den rette post (`red_apply_reimport_import_reverse` logger ingen hændelser og kan ikke findes); et ejerforhold findes på både person og
  gods; slettede fakta og relationer findes; fortrydelser følger med; et samlet sæt giver korrekt `antal_poster`;
  grænser og roller afvises; spærringen afviser bogens udsagn og tillader billeder, samme-person og rækker uden påstand;
  oprettelse af et ejerforhold (tilføjet eller kopieret) kan fortrydes trods spærringen, så længe bogen ikke siden har fået en påstand på samme relation; har den det, afvises fortrydelsen, og bogens udsagn består.
  `test-kort-perioder.sql` (7c) og `test-godser-fase1.sql` (f) sletter i dag et sådant ejerforhold med
  `red_slet_relation` og får en anden vej til samme kontrol. To samtidige forløb (sletning mod ny påstand) prøves i begge rækkefølger.
  To faner, der gemmer samtidig, hvor den ene intet ændrer, giver aldrig »Fortryd« på den andens sæt. En gammel
  historietitel med en slettet persons navn vises ikke. Opgraderingstest fra prods commit.
- **Web (vitest):** gemt/fejlet/øvetilstand for hver formular; fortryd-reglerne; alle `art` har dansk tekst; hver
  handling i afsnit 5 spørger; ugemte ændringer ved hvert udgangspunkt.
- **Paritet:** de nye kald tilføjes og `hist_for_subjekt` omklassificeres i `paritet.test.ts` i PR 3.
- **Web (Playwright, ny):** åbn person → ret dødsår → kvittering → fortryd; slet egen oplysning → spørg → annullér;
  forlad med ugemt. Supabase er mocket som i de øvrige e2e-tests.
- **Prod efter PR 2:** kun læsning: alle 105 sæt uden subjekt, som har hændelser, kan findes på mindst én post, og tidskravet er målt.
- **Projektejerens prøve efter PR 3:** ret én oplysning, find den i historikken, og fortryd den.

## Overladt til udvikleren

Filopdeling (nye dele lægges uden for `Redaktion.tsx`), farver og placering inden for designsystemet, SQL-form og
eventuelle indekser, ordlyd af de enkelte tekster inden for tonen her.
