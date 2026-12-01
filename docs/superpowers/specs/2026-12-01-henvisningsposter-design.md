# Henvisningsposter og fejlposter: hovedopslaget markeres som data (#541, rest)

Status: godkendt 2026-12-01 (projektejeren; også den dæmpede note for udækkede fakta). Ændret under bygningen af
controllerens afgørelser (se »Afgørelser under bygningen« sidst); foldningen af oversigtsomtaler derfra er
**godkendt af projektejeren i previewet 2026-12-01**. Bygger videre på #545 (spec `2026-11-30-samme-person-to-gange-design.md`), som løste
gruppen »én egen post + omtale som ægtefælle«. Eksemplerne i regler og tests er opdigtede. Afsnittet »Data« nævner de
virkelige rækker, fordi ceremonien skal ramme netop dem (alle afdøde, publicerede udgaver; ingen datoer gengives).

## Hvorfor

Samme person står nogle gange to gange i én udgave, og personsiden viser så hvert faktum to gange. #545 klarede de
tilfælde, hvor den ene række ingen egen koordinat har. Tilbage er rækker, hvor **begge** har en koordinat i udgaven, og
hvor siden ikke kan se, hvilken der er hovedopslaget:

- **Henvisningsposter:** bogen giver selv en henvisning et nummer: »<navn> …, se IV. Den lensgrevelige linje …«
  (2018-20 III-104 → IV-1).
- **Oversigtsomtaler:** 1939's nedstigningsoversigter omtaler en person kort, og stamrækken har den fulde post.
- **Fejlposter:** bogen har samme barn to gange med forskellige data; projektejeren vurderer den ene som fejl
  (1939 V-1 → V-5; 2018-20 har kun den rigtige).

Projektejeren (2026-12-01): markeringen skal **gemmes som data**, også for de eksisterende data i prod, så siden ikke
gætter. Det er samtidig den rette form for rodårsagen: næste import kan skrive samme markering, når den læser
»se nr. N«, »se IV« eller »(se S. N)«.

## Mål

1. Hvert faktum vises én gang, når bogen har en henvisnings-, oversigts- eller fejlpost for personen i udgaven.
2. Ingen af bogens oplysninger forsvinder: det, hovedopslaget ikke siger, ses stadig i udgavens visning.
3. Et barn, som bogen har to gange, og som redaktionen vurderer som fejl, vises i træet med mærket
   **»Formentlig fejl i DAA 1939«** i rød (konfidens-)stil (projektejeren 2026-12-01).

**Ikke-mål:** #543 (titel under »Fornavne«; eget forløb bagefter), et udgave-perspektiv i stamtræet, at importen følger
henvisninger nu (genimport-spor uden aktivt programmål; se »Rodårsag«), de 13 søskendepar med samme navn.

**Anti-mål:** en skjult afvigelse (falsk ✓ eller forsvundet værdi); en markering, der sletter eller overskriver en
påstand; en relation, der lækker ind i stamtræ, eksport eller andre læsere som en almindelig person-relation.

## Tilgange (valgt: A)

- **A. Ny relationsrolle mellem de to poster** (valgt af projektejeren 2026-12-01). Kontrolleret vokabular, skrives
  med en egen `red_*`-writer med påstand, citation og konklusion (se »Skrivevej og kilde«) i et change_set (kan
  fortrydes), læses filtreret pr. rolle som `sammenlagt_i` (#471). Passer til invariant 1 og 2.
- B. Markering i kildelaget (`private.source_record.record_kind`; 1939 har allerede 2 `cross_reference`). Afvist:
  »fejl i bogen« er redaktionens dom, ikke kildens; 1939's oversigtsrækker har ingen placering; kræver skrivning uden
  for `red_*` og en signaturændring af koordinatkaldet.
- C. Nyt faktum på posten, der peger på hovedopslaget. Afvist: et faktum om posten, ikke om personen; skal filtreres
  ud af faktalister, eksport osv. overalt.

## Data: to roller

Grunden ligger i **rollen** (to roller), så der ikke behøves en `kvalifikator`. Kilden gemmes efter invariant 1:

| Rolle | Subjekt → objekt | Betyder | Hvem siger det |
|---|---|---|---|
| `henviser_til` | person-række (henvisningsposten) → person-række (hovedopslaget) | bogens post er en henvisning | bogen |
| `fejlpost_af` | person-række (fejlposten) → person-række (den rigtige post) | redaktionen vurderer posten som bogens fejl | redaktionen |

Begge går mellem **rå række-id'er** (ikke kanoniske), fordi markeringen gælder en bestemt post.

**Skrivevej og kilde.** `red_relation` gemmer kun relationen (ingen påstand, konklusion eller citation) og bruges
**ikke**. I stedet en ny `red_marker_post(p_fra bigint, p_til bigint, p_rolle text, p_source_id bigint, p_citat text)`
efter mønstret fra `red_hoerer_under` (#471): i ét change_set skrives relationen, en påstand (`vaerdi_tekst` = rollen,
`uforanderlig = true`), en citation og en konklusion (`afklaret`, `blaastemplet_af` = »Redaktør (henvisningsposter)«).

- `henviser_til`: `p_source_id` er **påkrævet** og skal være den udgave, hvor begge rækker har koordinat;
  `p_citat` er henvisningspostens ordlyd (fx »… se IV. Den lensgrevelige linje …«). Kvalitet `primær`.
- `fejlpost_af`: `p_source_id` er NULL (redaktionens vurdering, ikke bogens udsagn); `p_citat` er **påkrævet** og
  begrunder vurderingen (fx »DAA 2018-20 kender kun den rigtige post; projektejeren 2026-12-01«). Kvalitet `sekundær`.
- Afvises uden kilde: ingen markering uden enten udgave eller begrundelse.

Ny `red_*`-funktion → de tre lister (`db-rls.sql`, `db-verify.sql`, ACL-blokken i `db-migrations.sql`), GRANT kun til
`authenticated`, rolle-gate `redaktion`, fortryd/slet-låsen delt som de øvrige writere. Sletning af en markering går
gennem `red_slet_relation`, som allerede sletter evidensen i FK-orden.

**Invarianter** (trigger, efter mønstret fra `sammenlagt_i`; læsbare fejlkoder):
- subjekt og objekt er `person`, forskellige rækker;
- højst én udgående `henviser_til`/`fejlpost_af` pr. subjekt-række; ingen kæde (objektet har ingen udgående af de to);
- begge rækker har en koordinat i **samme** udgave (`public_person_source_coordinates`), ellers afvist;
- `henviser_til` kræver, at de to rækker er i samme `samme_som`-komponent (en henvisning er altid samme person).
  `fejlpost_af` kræver det ikke (Christiane-tilfældet, variant 2).

Vocab-rækker for de to roller (hvis `relation.rolle` er bundet til vocab — bygger tjekker). Ny trigger = DDL: blok i
`db-migrations.sql`, asserts i `db-verify.sql`, ingen ny anon-grant (relation læses allerede af anon via RLS;
bygger bekræfter, at politikken dækker person→person for offentlige personer).

## Klassifikation af de 17 grupper + sweep (prod 2026-12-01, kun læsning, alle afdøde)

| Slags | Rækker (fra → til) | Udgave | Disposition |
|---|---|---|---|
| Henvisning | 178 → 298, 255 → 392 | 2018-20 | `henviser_til` |
| Henvisning | 1772 → 1035 (»Efterslægt: Stamrække I«) | 1939 | `henviser_til` |
| Henvisning, ukoblet | 58 → 137 (I-29 »se II. Linjen Gallentin«) | 2018-20 | `samme_som` 58 → 137 **og** `henviser_til`; 137 får dermed sine forældre. Målt: 58 har kun navn (samme tekst som 137) og barn-koblingen til familie 28; 137 har navn, død og ægteskab → ingen nye dubletter |
| Fejlpost | 1355 → 1359 (V-1 → V-5) | 1939 | `fejlpost_af` (allerede samme komponent) |
| Fejlpost, ukoblet | 1235 → 1237 (IV-1 → IV-3) | 1939 | `fejlpost_af`, **ingen** samme_som (variant 2) |
| Oversigt | 1017, 1021, 944, 991, 992, 1013, 942, 1802, 948, 978, 974, 977 | 1939 | ingen markering: udledes (se nedenfor); 12/12 bekræftet af `private.overview_mention_narratives` |
| Uafklaret | 1804 / 937 (to afsnit om Gotskalk) | 1939 | ingen markering; vises som i dag |

Sweep efter »se nr.«, »se S.«, »se IV.«, »Efterslægt: Stamrække«, »Descendens: se« i korte tekster uden for de 17
grupper fandt kun 58 som ægte henvisningspost; de øvrige er henvisninger inde i fulde poster.

## Visning

### Personside, valgt udgave U (core, `editionFacts.ts`)

En række X er **markeret** i U, når den har `henviser_til`/`fejlpost_af` til en række Y, og både X og Y er blandt
personens rækker med koordinat U. En række X er **oversigt** i U, når dens koordinat i U er `legacy_external_id`, og
personen har netop én række med en `placement`-koordinat i U (= 6d-2a's regel). Acceptkriterium (min afgørelse):
klientreglen skal give præcis de 12 rækker, som `overview_mention_narratives` giver på prod-data; enhver afvigelse
stopper bygningen og rapporteres, før reglen bruges.

- **Oversigt** (ændret; *godkendt af projektejeren i previewet 2026-12-01*, se »Afgørelser under bygningen«): foldes som en
  markeret række (nedenfor), med placement-rækken som Y. Fakta, Y dækker, vises ikke; udækkede vises som dæmpet note,
  uden »(formentlig fejl i bogen)« (`fejl: false`), og indgår ikke i U's pulje. Oprindelig regel: som #545's omtale
  (udækkede som almindelige linjer i puljen).
- **Markeret (henvisning eller fejlpost):** fakta, Y dækker, vises ikke. **Udækkede fakta vises som dæmpet note** under
  den tilsvarende linje (eller som egen dæmpet linje, hvis Y mangler typen): »DAA U nævner [ham/hende] også
  <frase>: <værdi>«, ved fejlpost tilføjet »(formentlig fejl i bogen)«. Frasen følger reglen for postens sted under
  »Afgørelser under bygningen« (»på s. N« / »som III-9«). De indgår ikke i U's pulje, så de
  hverken giver ✓ eller »Kun i …« eller noter i andre udgavers visning. **Godkendt af projektejeren 2026-12-01.**
  Konsekvens at godkende: i 2018-20-visningen forsvinder »DAA 1939 skriver også: <fejlpostens årstal>« ved fødslen,
  og 1939's rigtige dato giver ✓. Værdien står stadig i 1939-visningen som dæmpet note. **Afvises forslaget:** udækkede fakta
  vises som almindelige linjer og indgår i puljen (som #545's omtaler); kun de dækkede forsvinder. Mål 2 holder i begge.
- **Datoer uden struktur:** fejlposten V-1 har datoer uden `date_min`, og V-5's død har kun året, så `daekker` folder
  dem ikke. For markerede rækker dækker Y også, når den viste tekst er ens efter `faktaVaerdierEns` (bygger tester, at
  det aldrig dækker en afvigende tekst). Navne følger `navnDaekker` uændret; et udækket navn (»Anna komtesse af Lund«
  mod »Anna af Lund«, opdigtet) bliver dæmpet note.
- `valgt == null`, H1, leveår, statuslinje og `relativeDatoer` er uændrede.

### Stamtræ og personside for en ukoblet fejlpost (core + web + mobil)

Gælder kun `fejlpost_af`, hvor X og Y er i **forskellige** komponenter (efter samme_som-sammenlægning; læses på
kanoniske id'er):

- Kortet for X får mærket **»Formentlig fejl i DAA <udgave>«** i den røde konfidens-stil, **i stedet for** »Kun i …«.
  Tooltip (godkendt ordlyd, se »Afgørelser under bygningen«): »DAA <udgave> nævner [hende] to gange: født <årX>
  (<sted X>) og født <årY> (<sted Y>). Redaktionen vurderer, at den første er en fejl.« Funktionen ligger i core ved siden af `kunIAeldreTekst`, så web (`FokusTrae.tsx`) og mobil (`tree.tsx`,
  `person/[id].tsx`) bruger samme tekst.
- X's personside får en linje under statuslinjen med samme tekst og et link til Y. Y's personside får spejllinjen:
  »DAA <udgave> nævner også [hende] <frase X> (født <årX>); redaktionen vurderer, at den post er en fejl.«, med link
  til X (min afgørelse: begge
  sider skal kunne se tvivlen, invariant 7).
- Mærket erstatter »Kun i …« **overalt, hvor `kunIAeldreTekst` bruges i dag** (trækort på web og mobil, mobilens
  børneliste på personsiden). Ingen kontekstparameter (min afgørelse).
- X og Y er forskellige personer, så X's side viser X's egne fakta én gang som i dag; dæmpningen inden for én
  personside (ovenfor) gælder kun rækker i samme komponent. Mål 1 gælder pr. personside.
- Henvisninger og fejlposter **inden for** én komponent ændrer intet i træet (der er kun ét kort).

### Læsning

Web og mobil henter de to roller i ét filtreret opslag (`.eq('subjekt_type','person').in('rolle',[...])`) ved
modelindlæsning og giver dem med til core som rå par `{fra, til, rolle}`. Ingen ny RPC. Eksisterende person→person-
læsere filtrerer allerede på rolle (`sammeSomKanter`, `presensLinjer`, `public.ts`); bygger gennemgår også
`redaktionRead`, mobilens `load.ts:283` (ufiltreret relationshentning), sletning/fortryd og eksport.

## Ceremoni i prod (efter mønstret fra #542)

1. DDL (trigger, vocab, verify) i prod **før** merge. Klienten tåler, at rollerne ikke findes endnu (tomt opslag).
2. Data, kørt som redaktør: `red_samme_som(58, 137)` og seks `red_marker_post`-kald (tabellen ovenfor), hver med
   kilde efter reglerne ovenfor. Hvert kald giver sit eget change_set (fortrydes enkeltvis).
   Måling → prøve med RAISE/ROLLBACK → projektejerens ja → skrivning → `red_fortryd_change_set(<id>)` som fortryd.
3. Prod-tjek af de berørte sider i begge udgaver; note i `database-current-state.md`.

## Beslutning (skrives i `docs/decisions.md`)

Trin 6e §5.2/§5.3 får endnu en undtagelse (ud over #545): fakta fra en post, som bogen eller redaktionen har markeret
som henvisning eller fejl til en anden post i samme udgave, er ikke selvstændige udsagn i udgavens visning. Det, som
hovedopslaget ikke dækker, vises som dæmpet note og indgår ikke i puljen. De to roller er kontrolleret vokabular.

## Rodårsag (note, ikke bygget)

Importen bør skrive `henviser_til`, når den møder en henvisningspost (»se IV«, »Efterslægt: Stamrække I«), og
`samme_som` til hovedopslaget i stedet for en ny, ukoblet person. Det noteres i `docs/decisions.md` og #424 som krav til
næste udgaves import under genimport-styringen. De 14 ægtefælleomtaler fra #545 markeres ikke (deres visning er løst).

## Tests (opdigtede fixtures)

- Henvisningspost med navn i anden form → én navnelinje + dæmpet note; dato, hovedopslaget har → én linje.
- Fejlpost med anden fødsel og samme død → én fødselslinje + dæmpet note med »(formentlig fejl i bogen)«, én dødslinje.
- Fejlpost med dato uden struktur og ens tekst → dækket.
- Markeret rækkes værdi indgår ikke i anden udgaves note eller ✓.
- Oversigtsrække (legacy) + én placement → som #545; to placements uden markering → uændret.
- Ukoblet fejlpost → træmærke »Formentlig fejl i DAA …« i stedet for »Kun i …«; koblet → intet mærke.
- Trigger: afviser kæde, to udgående, forskellig udgave, `henviser_til` på tværs af komponenter, ikke-person.
- `red_marker_post`: skriver relation + påstand + citation + konklusion i ét change_set; afviser `henviser_til` uden
  udgave og `fejlpost_af` uden begrundelse; ikke-redaktør afvises; fortryd fjerner alle fire.
- V1-invarianten fra #545 udvides: hvert faktum fra en markeret række er enten dækket eller står som dæmpet note.

## Tilbage til bygger

Fejlkodernes navne, notens præcise placering i web/mobil, om vocab-binding findes, og hvordan core får koordinatens
`provenance_kind` med (koordinatkaldet returnerer den allerede).

**mobil:** følger med her (core-regel, træmærke, personside-linje, filtreret relationsopslag).

## Afgørelser under bygningen (controlleren 2026-12-01)

Bindende for koden på grenen (ledgerens »Ruling«-linjer). Punkt 1 blev **godkendt af projektejeren i
previewet 2026-12-01** (runbookens trin før prod-DDL'en); de øvrige følger af den godkendte spec eller af projektejerens afgørelser
undervejs.

1. **Oversigtsrækker foldes som markerede rækker** — *godkendt af projektejeren i previewet 2026-12-01.* Målt i prod 1/12: 1939's
   oversigt skriver groft (et år mod den fulde dato, en kortform af navnet, en »til <gods>«-hale), så #545's dækningsregel
   foldede ingen af de 12 grupper, og hvert faktum stod stadig to gange (mål 1 og 2 vejer tungere end mekanismen »som
   #545«). Derfor: det, placement-rækken dækker, vises ikke; det udækkede vises som dæmpet note med `fejl: false` (ingen
   »(formentlig fejl i bogen)«) og er ude af puljen. Frasen er `på s. N`, når oversigtsrækkens koordinat har en trykt
   side, ellers `i oversigten` (oversigtsrækkens nr, fx »1939-51«, er et internt id, som læseren ikke kan slå op).
   Koster: en grov oversigtsværdi står dæmpet i stedet for som linje. Siger projektejeren nej, ændres foldningen af
   oversigtsrækker før merge.
2. **Postens sted** (projektejeren 2026-12-01; i 1939 er linje-nr ikke entydigt): har koordinaten en trykt side →
   `s. ${side}` og frasen `på s. ${side}`; ellers postnummeret `${linje}-${nr_label ?? nr}` og frasen
   `som ${linje}-${nr}`. Fx `på s. 57`, `som III-9` (opdigtede). Kommer en frase fra en koordinat i en anden udgave end
   den viste, bruges `et andet sted` (markeret) eller `i oversigten` (oversigt).
3. **Godkendt ordlyd** (`${pron}`: `ham` for `koen === 'mand'`, `hende` for `'kvinde'`, ellers `personen`):
   - Tooltip og personsidelinje for fejlposten X: `${label} nævner ${pron} to gange: født ${årX} (${stedX}) og født
     ${årY} (${stedY}). Redaktionen vurderer, at den første er en fejl.` Mangler et fødselsår, udelades `født ${år} `
     for den post. Eksempel (opdigtet): `DAA 1939 nævner hende to gange: født 1743 (s. 57) og født 1745 (s. 58).
     Redaktionen vurderer, at den første er en fejl.`
   - Spejllinjen på Y (link til X): `${label} nævner også ${pron} ${frase(X)}${årX ? ` (født ${årX})` : ''};
     redaktionen vurderer, at den post er en fejl.` Eksempel (opdigtet): `DAA 1939 nævner også hende på s. 57 (født
     1743); redaktionen vurderer, at den post er en fejl.`
   - Dæmpet note: `${label} nævner ${pron} også ${frase}: ${vaerdi}`, ved `fejlpost_af` tilføjet
     ` (formentlig fejl i bogen)`. Eksempler (opdigtede): `DAA 2018-20 nævner hende også som III-9: Anna komtesse af
     Lund`, `DAA 1939 nævner hende også på s. 57: 1702 (formentlig fejl i bogen)`.
4. **Fødselsåret** i tooltip og spejllinje er personens `Person.born` i modellen (år), ikke en ny tolkning af
   `visning_foedt` — samme betydning, ingen ny parser.
5. **Skrivevejen i databasen** er `red_marker_post` (ikke `red_relation`). Reglerne håndhæves af to triggere på
   `relation`: `trg_postmarkering_vagt` (BEFORE, straks: `POSTMARKERING_ROLLE`, `_DUBLET`, `_KAEDE`) og den udskudte
   `trg_postmarkering_udskudt` (CONSTRAINT TRIGGER, DEFERRABLE INITIALLY DEFERRED, via `private.postmarkering_tjek`:
   `POSTMARKERING_KOMPONENT`, `_KOORDINAT`, og derefter `POSTMARKERING_KILDE`: en afklaret konklusion, hvis valgte
   påstand gælder relationen og har en citation). Udskudt, fordi fortryd (fx af `red_slet_person`) genskaber rækker i
   omvendt rækkefølge, så markeringen kan komme tilbage før samme_som-konklusionen, koordinaterne og evidensen.
   KILDE-kravet lukker sidedøren `red_relation`, der ellers kunne skrive rollen uden evidens, mens klienterne folder på
   rollen alene. `red_marker_post` tjekker KOMPONENT og KOORDINAT selv før skrivningen, så redaktøren får fejlen straks.
6. **Dæmpning kun for `art === 'egen'`**, ikke omstridt og uden andre udsagn (en note kan ikke vise uenighed); ellers
   almindelig linje. **Fødenavn** kun på den markerede post → hovedopslagets navn deles ikke i »Fornavne«.
7. **Input-felterne** (`postMarkeringer`, `koordinatForPersonRaekke`, `koen`) sættes fra modellen ved kaldet af
   `byggUdgaveFakta` (web `personVisning.tsx`, mobil `personUdgave.ts`), ikke via `fetchPersonDetail`.
