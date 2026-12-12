# Steder i Redaktion: omdøb, opret, læg sammen, flyt fakta og ret navneformens detalje (web)

Opgave 13's web-del (#602). Databasedelen er i prod: fase 3 (§93) gav writerne `red_ret_sted`, `red_opret_sted`,
`red_sammenlaeg_sted`, `red_flyt_fakta_sted` og læseren `red_sted_navneformer`; §95 gav `red_ret_navneform_detalje`.
Ingen af dem har i dag en skærm. Grundlag: [fase 3-designet](2026-12-10-steder-navneform-design.md) (afsnit »UI«) og
[detaljedesignet](2026-12-12-steder-navneform-detalje-design.md).

## Hvorfor

Stedlisten har stadig dubletter og skæve navne efter importen (fx »koret i Slesvig Domkirke« ved siden af »Slesvig
Domkirke«). Fase 4 ryddede de 328 afgørelser i én kørsel, men redaktøren kan ikke selv rette det næste fund uden et
script. To par fra fase 4 står forskelligt i prod (»Kor«/»koret« og »… gravsted«/»Det … gravsted«) og skal ensrettes
med »Ret detalje«. Målet er, at redaktøren kan gøre alt dette fra Redaktion → Steder, med fortryd i Historik.

## Mål

- Redaktøren kan omdøbe et sted (og ændre type og forælder), oprette et nyt sted, lægge to steder sammen, flytte udvalgte
  fakta til et andet sted og rette eller fjerne en navneforms detalje.
- Hver handling viser, hvad der sker, før den skrives, og kan fortrydes i stedets Historik (writerne laver ét
  ændringssæt).
- Placeringsskærmen (koordinat, kort, »Brugt af«) virker som i dag.

## Ikke-mål

- Redigering i mobilappen (#664). Mobilen læser allerede detaljen i Livsrejse og på kortet.
- At tilføje en detalje til en navneform uden detalje, og en detalje pr. faktum (projektejerens valg 12/12).
- Ændringer i databasen. Alt sker gennem de eksisterende writere.
- Sted i faktumlinjen på personsiden (#687).

## Anti-mål

- En detalje skrives aldrig ved en persons faktum, og skærmen må ikke få redaktøren til at skrive noget om en person i
  den: detaljen er offentlig stedtekst for alle begivenheder på navneformen.
- En sammenlægning må ikke ske ved et fejlklik eller i den forkerte retning.
- »Flyt til samme sted med tom detalje« må ikke tilbydes som en måde at fjerne en detalje på (writeren svarer OK uden at
  ændre noget).

## Fremgangsmåde

Overvejet:
- **A. Alt i ruden under hinanden** (navn kan rettes i overskriften, nye afsnit over kortet). Let at finde, men ruden
  bliver lang, og kortet skubbes ud af syne.
- **B. Faneblade** (»Kort«, »Navn og navneformer«, »Brugt af«). Ryddeligt, men »Brugt af« kommer væk fra kortet, hvor
  den hjælper ved placering.
- **C. En knaprække under navnet; hver tung handling åbner sin egen dialog; navneformer og »Brugt af« bliver
  sammenklappelige afsnit i ruden.** **Valgt af projektejeren 13/12.** Placeringsskærmen ændres mindst, og
  sammenlægning og flytning får plads til forklaring og en bekræftelse, før noget skrives.

```
[+ Nyt sted]                        │ Slesvig Domkirke
[filtre] [søg]                      │ Kirke · under Slesvig
liste …                             │ [Ret navn…] [Læg sammen…]
                                    │ [søg på kortet] [koordinat] (præcis/omtrentlig) [Gem]   (som i dag)
                                    │ ▸ Navneformer
                                    │   Slesvig Domkirkes Kor — Kor · gælder 2 begivenheder · rettet af redaktionen [Ret] [Fjern]
                                    │ ▸ Brugt af   ☐ Begravelse … ☐ Dåb …   [Flyt valgte til…]
                                    │ [kort]
```

## Skærmens dele

### DAA-stedvælger (ny, genbruges af alle dialoger)

Målvælgeren søger i DAA's egen stedliste (`red_kortredaktoer_liste`, som siden allerede har i hukommelsen), ikke i
OpenStreetMap: `StedSoeg.tsx` søger i OSM og bruges kun til at finde et punkt på kortet (rettelse af fase 3-designet,
som pegede på `StedSoeg` som målvælger). Søgning på navn uden hensyn til store/små bogstaver og accenter; hvert hit
viser »navn · type · forælder«. Vælgeren kan udelukke id'er (det valgte sted selv) og steder af typen
`relativ_henvisning` (writerne afviser dem som mål: `PLACE_RELATIV`).

### Nyt sted

Knappen **[+ Nyt sted]** over listen åbner en dialog med Navn, Type (ordlisten `place_type` fra `vocab`, uden
`relativ_henvisning`) og Forælder (DAA-stedvælger, valgfri). `red_opret_sted` svarer `{id, ny}`: ved `ny: false` fandtes
stedet allerede, og skærmen siger det og vælger det i listen. Efter oprettelse vælges det nye sted (det mangler et punkt
og står derfor i filteret »Mangler på kortet«).

### Ret navn…

Dialog med Navn, Type og Forælder, forudfyldt. Tekst: »Det gamle navn gemmes som navneform.« Kalder `red_ret_sted`.
Ingen ændring giver intet ændringssæt; skærmen siger »Intet at ændre«. `PLACE_DUBLET` (et andet sted har samme navn,
type og forælder; dets id står i fejlens DETAIL) vises som en sætning med en knap »Læg sammen med det i stedet«, der
åbner sammenlægningsdialogen med det sted som mål.

### Læg sammen…

Bred dialog. Overskrift: »Læg ›[valgt sted]‹ sammen med …«. Målet vælges med DAA-stedvælgeren. Når målet er valgt:

- En linje, der gør retningen tydelig: »›[valgt]‹ forsvinder. Dets fakta, godser, underordnede steder og navneformer
  flyttes til ›[mål]‹.« og en knap **Byt om**.
- Begge steders »Brugt af« side om side (samme komponent som i ruden, uden afkrydsning).
- Feltet **»Detalje (vises på personen)«**, forudfyldt med den del af det forsvindende steds navn, der ikke er målets
  navn: »koret i Slesvig Domkirke« + mål »Slesvig Domkirke« → »koret«. Indeholder navnet ikke målets navn, står feltet
  tomt. Hjælpetekst: »Detaljen beskriver stedet, ikke personen. Den vises ved alle begivenheder, der flyttes.«
- Afkrydsning **»Det gamle navn kan søges frem«** (`p_opslag`, standard til).
- Tekst: »Bogens ordlyd bevares, og sammenlægningen kan fortrydes i Historik.«
- Knappen **Læg sammen** (bekræftelse sker ved selve knappen i dialogen; ingen ekstra ja/nej-boks).

Efter sammenlægningen vælges målet i listen, og svaret vises kort: »Flyttet: N fakta, N godser, N underordnede steder«
og, hvis begge havde et punkt, »Målets punkt er beholdt; afstanden var X km«.

### Navneformer (afsnit i ruden)

Liste fra `red_sted_navneformer`: navneform, detalje (eller »—«), »gælder N begivenheder« (`antal_fakta`, tæller også
skjulte fakta), mærket »rettet af redaktionen« når `detalje_redaktion` er sand. Afsnittet er åbent, når stedet har
navneformer, og viser »Ingen navneformer« ellers.

- **[Ret]** kun på en form med detalje: feltet bliver redigerbart med Gem/Annullér. Tekst over feltet: »Gælder alle N
  begivenheder med denne navneform. Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.« Gem er
  slået fra, når feltet er tomt eller uændret (en tom detalje er »Fjern«). Kalder `red_ret_navneform_detalje(id, tekst)`.
- **[Fjern]** kun på en form med detalje: bekræftelse »Detaljen fjernes fra N begivenheder. Den kan ikke tilføjes igen
  her, men fjernelsen kan fortrydes i Historik.« Kalder `red_ret_navneform_detalje(id, null)`.

### Brugt af (afkrydsning og flyt)

»Brugt af« får en afkrydsning pr. faktum (ikke ved godser og børn) og **»Vælg alle viste«**. Når mindst ét er valgt,
vises **[Flyt valgte til…]**, som åbner en dialog:

- Mål med DAA-stedvælgeren (det valgte sted udelukket).
- Feltet **»Navneform (bogens ordlyd)«**, forudfyldt med det nuværende steds navn, undtagen når stedet er en
  `relativ_henvisning` (så er det tomt; writeren afviser en relativ ordlyd). Tomt felt = faktaene mister deres kobling
  til en navneform på det gamle sted.
- Feltet **»Detalje (vises på personen)«**, kun aktivt når navneformen er udfyldt (writeren kræver en form).
- Tekst: »N begivenheder flyttes. Bogens ordlyd bevares, og flytningen kan fortrydes i Historik.«

Er »Brugt af« afkortet (»Viser de første N af M fakta«), kan kun de viste vælges; teksten siger det.

### Låste steder

Et sted, som en 7b-import har skrevet med åbent fortrydelsesvindue (`laast_7b`), får knapperne slået fra med den
eksisterende tekst »Låst: ny import kan stadig fortrydes«. En navneform kan være låst uden at stedet er det; skærmen
viser så writerens `PLACE_7B_LAAST` som fejltekst.

## Skrivning og efter-gem

- Nye `Change`-varianter i `web/src/data/redaktionWrite.ts`, efter mønstret for `placerSted`: `opretSted`, `retSted`,
  `sammenlaegSted`, `flytFaktaSted`, `retNavneformDetalje`. De står i `KRAEVER_GYLDIGT_KALD` og i `IKKE_DEGRADERBAR`
  (etiket »Stedredigering«): de kan aldrig blive et forslag. Siden kører dem gennem den eksisterende
  `kor`/`submitChange`, så dry-run (»dette ville blive sendt«) og rolle virker som resten af Redaktion.
- Efter et vellykket kald genindlæses stedlisten, navneformerne og »Brugt af«, og Historik får et nyt revisionsnummer
  (som ved placering). Skrivninger sker én ad gangen (den eksisterende spærre).
- Ny læseadapter `hentNavneformer(placeId)` i `web/src/data/kortredaktoer.ts`. `red_sted_navneformer` registreres i
  paritetstesten som web-only med henvisning til #664; skrivene går gennem dispatcheren.

## Fejltekster

Hver `PLACE_*`-kode fra writerne får en dansk sætning, der siger, hvad der skete, og hvad redaktøren kan gøre, uden
koden. De vigtigste:

| Kode | Tekst (retning) |
|---|---|
| `PLACE_DUBLET` | Der findes allerede et sted med samme navn, type og forælder. Læg dem sammen i stedet. |
| `PLACE_DETALJE_KONFLIKT` | Målet har allerede en anden detalje for samme navneform. Ret den ene detalje først. |
| `PLACE_PLACER_MAAL_FOERST` | Stedet, der forsvinder, har et punkt eller Wikidata-ID, som målet mangler. Placér målet først. |
| `PLACE_QID_KONFLIKT` | De to steder har forskellige Wikidata-ID'er. Afklar, hvilket der er rigtigt, før de lægges sammen. |
| `PLACE_HAR_HENVISNINGER` | Stedet bruges et sted, som sammenlægningen ikke kan flytte (fx et mærke). Listen står i fejlens detaljer. |
| `PLACE_EFTERKOMMER` | Målet ligger under stedet, der skal forsvinde. Vælg et andet mål. |
| `PLACE_SAMME` | Vælg et andet sted end det, der lægges sammen. |
| `PLACE_TYPE_KONFLIKT` | Et sted med samme navn findes med en anden type. Vælg det, eller ret typen. |
| `PLACE_DETALJE_INGEN` | Navneformen har ingen detalje at rette. |
| `PLACE_DETALJE_FOR_LANG` | En detalje må højst have 200 tegn. |
| `PLACE_7B_LAAST` | Stedet eller navneformen er skrevet af en import, der stadig kan fortrydes. Vent, til den er afsluttet. |

Resten (`PLACE_NAVN_TOMT`, `PLACE_TYPE_UGYLDIG`, `PLACE_FORAELDER_UKENDT`, `PLACE_RELATIV`, `PLACE_PARENT_CYKEL`,
`PLACE_FORAELDER_DYB`, `PLACE_FLERE_KANDIDATER`, `PLACE_DETALJE_UDEN_FORM`, `PLACE_UKENDT`, `PLACE_FOR_MANGE_FAKTA`,
`PLACE_NAVNEFORM_RELATIV`, `PLACE_FAKTA_UKENDT`, `PLACE_NAVNEFORM_UKENDT`, `PLACE_DETALJE_UDENFOR_ORDLYD`,
`PLACE_DETALJE_TOM`, `PLACE_NAVNEFORM_LAAST`) får tilsvarende sætninger i planen. `ESTATE_*`-koderne fra triggerne
dækkes allerede af den eksisterende regel.

## Afgrænsning og levering

- Kun web (`web/src/components/kortredaktoer/`, `web/src/data/`). Ingen DDL, intet prod-trin ud over Vercel (web går i
  prod ca. 3 min efter merge).
- PR'en får linjen »mobil: læsning følger med (Livsrejse og kort viser detaljen); redigering i #664«.
- Tests (vitest) for hver dialog og afsnittet Navneformer: forudfyldt detalje, retning og Byt om, PLACE_DUBLET-knappen,
  Ret/Fjern med N, tomt felt = Gem slået fra, flyt med og uden navneform, relativt kildested, låst sted, dry-run- og
  live-sti for hver variant og fejltekster. e2e køres lokalt før merge efter CLAUDE.md, og resultatet skrives i PR'en.

## Afklaringer efter læsercheck (Claudes valg 13/12, ikke projektejerens)

- **Fejlens DETAIL:** dispatcherens fejl får også `details` og `hint` med (fælles for alle varianter; eksisterende
  fejlstier uændrede ud over de to ekstra felter). Knappen »Læg sammen med det i stedet« findes kun i »Ret navn…«, hvor
  `PLACE_DUBLET` har `place_id=<id>` i DETAIL; uden et id vises kun sætningen. `PLACE_HAR_HENVISNINGER` viser DETAIL
  under sætningen.
- **Svarfelter** (fra `schema.sql`, de samme i prod): `red_opret_sted` → `{id, ny}`; `red_ret_sted` → `{id,
  gammel_navneform_id}` (»Intet at ændre« afgøres ved, at dialogens værdier er lig de nuværende, så Gem er slået fra);
  `red_sammenlaeg_sted` → `{flyttet_fakta, flyttet_godser, flyttet_boern, …, koordinat: {afstand_km} | null}`;
  `red_flyt_fakta_sted` → `{flyttet, navneform_id, slettet_relativt}`; `red_ret_navneform_detalje` → `{id, place_id,
  detalje, detalje_redaktion, antal_fakta}`.
- **Forudfyldt detalje er kun et forslag**, som redaktøren altid kan rette. Den skal stå ordret i det forsvindende steds
  navn (writeren kræver det: `PLACE_DETALJE_UDENFOR_ORDLYD`), så den tages som et udsnit af navnet med navnets egne
  store/små bogstaver; ord som »i«, »på«, »ved« og et komma fjernes fra kanten mod målets navn. Kan forslaget ikke
  laves sikkert, står feltet tomt (hellere tomt end forkert). »Det Reventlowske gravsted på Selent Kirkegård« + mål
  »Selent Kirkegård« → »Det Reventlowske gravsted«.
- **Låst navneform:** `red_sted_navneformer` har ikke et låsefelt, og databasen ændres ikke; [Ret]/[Fjern] er aktive på
  ulåste steder, og en låst form giver writerens `PLACE_7B_LAAST` som fejltekst.
- **Brugt af og flyt:** `red_sted_brug` viser højst 500 fakta, writeren flytter højst 200 pr. kald
  (`PLACE_FOR_MANGE_FAKTA`). Valget begrænses til 200 med en tekst; efter en flytning genindlæses »Brugt af«, så resten
  kan flyttes i næste omgang. Tilbagetrukne fakta kan vælges (de står stadig på stedet; flytningen retter kun stedet).
- **Stedvælger og liste efter skrivning:** vælgeren bruger den liste, siden genindlæser efter hver skrivning. Er et af
  de to steder i sammenlægningen låst, er »Læg sammen« slået fra (også efter »Byt om«). Når et sted vælges efter
  oprettelse eller sammenlægning, nulstilles filter og søgning til »Alle«, så det er synligt i listen.
- **Typer:** ordlisten `place_type` læses fra `vocab` (læsbar for redaktører); alle typer undtagen `relativ_henvisning`
  kan vælges.
- **Paritetstesten** gælder databasekald; skrivene går gennem dispatcherens dynamiske `rpc`, så kun læseren
  `red_sted_navneformer` registreres. De nye varianter skal på de lister, dispatcheren selv har (typen, sættet
  ~907, `IKKE_DEGRADERBAR` og etiketterne); planen finder dem i koden.
- **Dialoger** bruger den eksisterende fokushåndtering `useModalFokus` (fokusfælde, Escape lukker) som
  `OpretPersonDialog`.

## Overladt til den, der bygger

Komponentopdeling og styling (følg de eksisterende i `kortredaktoer/`), præcis normalisering i DAA-stedvælgeren og i
forudfyldningen af detaljen (præpositioner som »i«, »på«, »ved« fjernes fra kanten), og om dialogerne er en fælles
dialogramme eller flere.
