# Steder i Redaktion: omdøb, opret, læg sammen, flyt fakta og ret navneformens detalje (web)

Opgave 13's web-del (#602). Databasedelen er i prod: fase 3 (§93) gav writerne `red_ret_sted`, `red_opret_sted`,
`red_sammenlaeg_sted`, `red_flyt_fakta_sted` og læseren `red_sted_navneformer`; §95 gav `red_ret_navneform_detalje`.
Ingen af dem har i dag en skærm. Grundlag: [fase 3-designet](2026-12-10-steder-navneform-design.md) (afsnit »UI«) og
[detaljedesignet](2026-12-12-steder-navneform-detalje-design.md).

## Hvorfor

Stedlisten har stadig dubletter og skæve navne efter importen (fx »koret i Slesvig Domkirke« ved siden af »Slesvig
Domkirke«). Fase 4 ryddede de 328 afgørelser i én kørsel, men redaktøren kan ikke selv rette det næste fund uden et
script. To par fra fase 4 står forskelligt i prod (»Kor«/»koret« og »… gravsted«/»Det … gravsted«) og skal ensrettes
med »Ret detalje«. Målet er, at redaktøren kan gøre alt dette fra Redaktion → Steder.

## Mål

- Redaktøren kan omdøbe et sted (og ændre type og forælder), oprette et nyt sted, lægge to steder sammen, flytte udvalgte
  fakta til et andet sted og rette eller fjerne en navneforms detalje.
- Hver handling viser, hvad der sker, før den skrives.
- Ret navn, sammenlægning, flytning og detalje kan fortrydes i Historik: ret navn og detalje i stedets egen Historik,
  sammenlægning og flytning i **målets** Historik (writerne skriver ændringssættet på målet). Oprettelse: se Kendte rester.
- Placeringsskærmen (koordinat, kort, »Brugt af«) virker som i dag.

## Ikke-mål

- Redigering i mobilappen (#664). Mobilen læser allerede detaljen i Livsrejse og på kortet.
- At tilføje en detalje til en navneform uden detalje på Ret-skærmen, og en detalje pr. faktum (projektejerens valg
  12/12). Fase 3-writernes egen regel, hvor en sammenlægning eller flytning udfylder en tom, ikke-delt form, er uændret.
- Ændringer i databasen. Alt sker gennem de eksisterende writere og læsninger.
- Sted i faktumlinjen på personsiden (#687).

## Anti-mål

- En detalje skrives aldrig ved en persons faktum, og skærmen må ikke få redaktøren til at skrive noget om en person i
  den: detaljen er offentlig stedtekst for alle begivenheder på navneformen. Hvert felt, hvor en detalje eller
  navneform skrives, siger det.
- En sammenlægning må ikke ske ved et fejlklik eller i den forkerte retning.
- En flytning eller sammenlægning må ikke ændre den præcisering, læseren ser (fx »Kor«), uden at redaktøren ser det: før
  skrivning som en mærket forventning, efter skrivning som en verificeret kvittering med direkte Fortryd.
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
[+ Nyt sted]                        │ Slesvig Domkirke  · #19
[filtre] [søg]                      │ Kirke · under Slesvig
liste …                             │ [Ret navn…] [Læg sammen…]
                                    │ [søg på kortet] [koordinat] (præcis/omtrentlig) [Gem]   (som i dag)
                                    │ ▸ Navneformer
                                    │   Slesvig Domkirkes Kor — Kor · gælder 2 begivenheder · rettet af redaktionen [Ret] [Fjern]
                                    │ ▸ Brugt af   ☐ Begravelse … ☐ Dåb …   [Flyt valgte til…]
                                    │ [kort]
```

## Skærmens dele

### Stedregister og DAA-stedvælger (ny, genbruges af alle dialoger)

Dialogerne bruger et stedregister fra hele stedtabellen, hentet med den eksisterende `getAll` og `.order('id')` (ét
kald afkortes ved 1.000 rækker): `from('place').select('id,navn,type,parent_id,lat,lon,wikidata_qid')` (tabellen er
allerede på paritetslisten og læses i `model.ts`). Arbejdslisten `red_kortredaktoer_liste`
bliver ved med at styre listen til venstre og placeringsfiltrene, men den udelader `land` og `region`, så den kan ikke
være register for forældre og mål.

Målvælgeren søger i registret, ikke i OpenStreetMap: `StedSoeg.tsx` søger i OSM og bruges kun til at finde et punkt på
kortet (rettelse af fase 3-designet, som pegede på `StedSoeg` som målvælger). Søgning på navn uden hensyn til
store/små bogstaver og accenter; hvert hit viser »navn · type · forælder · #id« (steder kan have samme navn, fx to
»Sandby Sogn«). Vælgeren kan udelukke id'er (det valgte sted selv) og steder af typen `relativ_henvisning` (writerne
afviser dem som mål: `PLACE_RELATIV`). Som **mål for sammenlægning og flytning** udelukkes også `land` og `region`: de
står ikke i arbejdslisten, så skærmen kender hverken deres 7b-status eller kan vise deres Historik; som **forælder**
kan de vælges. Et sted uden navn vises som »Uden navn · #id«.

### Nyt sted

Knappen **[+ Nyt sted]** over listen åbner en dialog med Navn, Type (ordlisten `place_type` fra `vocab`, uden
`relativ_henvisning`) og Forælder (stedvælgeren, valgfri). Under navnefeltet: »Stedets navn er offentligt.«
`red_opret_sted` svarer `{id, ny}`: ved `ny: false` fandtes stedet allerede, og skærmen siger det og vælger det. Efter
gem nulstilles filtre, søgning og »Kun mistænkelige navne«, og det returnerede id vælges. Er typen `land` eller
`region`, står det ikke i arbejdslisten; skærmen siger »Gemt (#id). Lande og regioner står ikke i arbejdslisten.«

### Ret navn…

Dialog med Navn, Type og Forælder, forudfyldt fra registret med de **nuværende rå værdier** (også en tom type og en
forælder af typen region). `red_ret_sted` overskriver navn, type og forælder på én gang, så dialogen sender altid alle
tre: uændrede felter sendes med deres nuværende værdi, en ryddet forælder som eksplicit `null`. Typefeltet viser den
nuværende værdi, også når den ikke er på listen over valgbare typer.

»Ret navn…« er slået fra på et sted af typen `relativ_henvisning` (»Afklares med ›Flyt valgte til…‹«). Under
navnefeltet: »Stedets navn er offentligt.« Tekst: »Det gamle navn gemmes som navneform, når stedet havde et
navn, navnet ikke er en relativ henvisning (fx ›s.st.‹), og det ændres mere end i stavemåde.« Typelisten tilbyder
ikke `land` og `region` (et sted, der blev det, forsvinder fra arbejdslisten og dermed fra sin Historik); er den
nuværende type en af dem, vises den og bevares. Gem er
slået fra, når navn (sammenlignet trimmet), type og forælder er uændrede. Et sted uden navn får et tomt navnefelt.

`PLACE_DUBLET` (et andet sted har samme navn, type og forælder; dets id står i fejlens DETAIL som `place_id=<id>`) vises
som en sætning med en knap »Læg sammen med det i stedet«, der åbner sammenlægningsdialogen med det sted som mål. Uden
et id i DETAIL vises kun sætningen.

### Læg sammen…

Bred dialog. Overskrift: »Læg ›[valgt sted]‹ sammen med …«. Målet vælges med stedvælgeren. Når målet er valgt:

- Begge steder vises som »navn · type · forælder · #id · punkt ja/nej · Wikidata-ID«, og en linje gør retningen
  tydelig: »›[valgt]‹ (#id) forsvinder. Dets fakta, godser, underordnede steder og navneformer flyttes til ›[mål]‹
  (#id).« Har begge et punkt, vises afstanden og »Målets punkt beholdes«. Knap **Byt om**.
- Begge steders »Brugt af« side om side (samme komponent som i ruden, uden afkrydsning).
- Feltet **»Detalje (vises ved begivenheden i Livsrejse og på kortet)«**, forudfyldt efter reglen nedenfor. Hjælpetekst:
  »Detaljen beskriver stedet, ikke personen, og er offentlig stedtekst. Den vises ved de flyttede begivenheder, der ikke
  allerede har deres egen navneform.« Har målet allerede en navneform med samme tekst som det forsvindende steds navn,
  vises dens detalje: »Målet har allerede navneformen med detaljen ›…‹«.
- Afkrydsning **»Importen må genkende det gamle navn som dette sted«** (`p_opslag`, standard til). Tekst: »Har
  redaktionen tidligere slået det fra, slås det ikke til igen her.«
- Tekst: »Bogens ordlyd bevares, og sammenlægningen kan fortrydes i ›[mål]‹s Historik.«
- Knappen **Læg sammen**. Den udløses kun ved klik: dialogen er ikke en formular, der sendes med Enter.

**Byt om** bytter de to steder, genberegner forslaget til detalje og nulstiller feltet.

**Før skrivning tjekker dialogen punkt og Wikidata-ID** (begge ligger i registret), med hver sin besked i stedet for
writerens fælles `PLACE_PLACER_MAAL_FOERST`:
- Det forsvindende sted har et punkt, målet mangler: »Placér ›[mål]‹ først; ellers går punktet tabt.« Knappen er slået
  fra.
- Det forsvindende sted har et Wikidata-ID, målet mangler: »›[valgt]‹ har Wikidata-ID X, som ›[mål]‹ mangler. Byt om,
  hvis ›[valgt]‹ er det rigtige sted, eller fjern dets ID, hvis det er forkert.« Knappen er slået fra. Placeringsruden
  får en knap **»Fjern Wikidata-ID«**, der virker også uden et punkt (den eksisterende `red_placer_sted` kan fjerne ID'et
  uden at sætte et punkt); i dag aktiverer afkrydsningen alene hverken Gem eller Fjern punkt.
- Forskellige Wikidata-ID'er: »De to steder har forskellige Wikidata-ID'er. Afklar, hvilket der er rigtigt.« Knappen er
  slået fra.

**Slået fra helt:** er et af de to steder låst af en 7b-import (`laast_7b` fra arbejdslisten; også efter Byt om), eller
er det valgte sted en `relativ_henvisning` eller er dets navn en relativ ordlyd (samme `er_relativ_ordlyd`-spejl som ved
flytning; writeren afviser at danne en navneform af den): »Afklares med ›Flyt valgte til…‹«. Er det forsvindende sted uden navn, er
detaljefeltet slået fra (writeren kræver et navn at hænge detaljen på).

Efter sammenlægningen nulstilles filtre og søgning, målet vælges, og svaret vises kort: »Flyttet: N fakta, N godser, N
underordnede steder«, og »Importgenkendelse slået fra på eksisterende navneform«, når `opslag_aendret` er sand.

**Regel for den forudfyldte detalje.** Forslaget er kun et forslag, som redaktøren altid kan rette. Det skal stå ordret
i det forsvindende steds navn (writeren kræver det: `PLACE_DETALJE_UDENFOR_ORDLYD`), så det tages som et udsnit af
navnet med navnets egne store/små bogstaver: målets navn fjernes, og ord som »i«, »på«, »ved« og et komma fjernes fra
kanten. Kan forslaget ikke laves sikkert (målets navn står ikke i navnet), står feltet tomt. Eksempler: »koret i Slesvig
Domkirke« + »Slesvig Domkirke« → »koret«; »Det Reventlowske gravsted på Selent Kirkegård« + »Selent Kirkegård« →
»Det Reventlowske gravsted«.

### Navneformer (afsnit i ruden)

Liste fra `red_sted_navneformer`: navneform, detalje (eller »—«), »importgenkendelse fra« når `opslag` er falsk,
»gælder N begivenheder« (`antal_fakta`, tæller også
skjulte fakta), mærket »rettet af redaktionen« når `detalje_redaktion` er sand. Afsnittet er åbent, når stedet har
navneformer, og viser »Ingen navneformer« ellers.

- **[Ret]** kun på en form med detalje: feltet bliver redigerbart med Gem/Annullér. Tekst over feltet: »Gælder alle N
  begivenheder med denne navneform. Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.« Gem er
  slået fra, når feltet er tomt eller uændret (sammenlignet trimmet; en tom detalje er »Fjern«). Kalder
  `red_ret_navneform_detalje(id, tekst)`.
- **[Fjern]** kun på en form med detalje: bekræftelse »Detaljen fjernes fra N begivenheder. Den kan ikke tilføjes igen
  her, men fjernelsen kan fortrydes i Historik.« Kalder `red_ret_navneform_detalje(id, null)` med eksplicit `null`.

### Brugt af (afkrydsning og flyt)

»Brugt af« får en afkrydsning pr. faktum (ikke ved godser og børn) og **»Vælg alle viste (højst 200)«**, der vælger de
første 200 og siger det (writeren tager højst 200 pr. kald: `PLACE_FOR_MANGE_FAKTA`). Når mindst ét er valgt, vises
**[Flyt valgte til…]**, som åbner en dialog:

- Mål med stedvælgeren (det valgte sted udelukket).
- Dialogen slår de valgte faktas nuværende detalje op i `fact_steddetalje` (redaktøren ser alle rækker; tabellen er
  allerede på paritetslisten). **Har de valgte forskellige nuværende detaljer** (også nogle med og nogle uden), er
  »Flyt« slået fra med teksten »Flyt begivenheder med forskellig præcisering hver for sig.«
- Feltet **»Navneform (bogens ordlyd)«**, forudfyldt med det nuværende steds navn, undtagen når navnet er en relativ
  ordlyd (klienten spejler `er_relativ_ordlyd` fra `schema.sql`; writeren afviser en relativ ordlyd uanset type) eller
  stedet er uden navn — så står feltet tomt. Tekst: »Navneformen bruges af importen til at genkende stedet; skriv kun
  bogens egen ordlyd, ikke prosa eller flere steder. Navneformen og dens detalje er stedtekst og kan blive vist
  offentligt — skriv aldrig noget om en person her.«
- Feltet **»Detalje (vises ved begivenheden i Livsrejse og på kortet)«**, kun aktivt når navneformen er udfyldt
  (writeren kræver en form). Under feltet: »Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.«
- **Før/efter-linje** før skrivning: »I dag: ›Kor‹ → efter flytning: ›…‹ / ingen« (se reglen for forhåndsvisning
  nedenfor).
- Er navneformfeltet tomt, og har de valgte en detalje i dag: advarslen »Præciseringen forsvinder fra N begivenheder.«
- Tekst: »N begivenheder flyttes. Bogens ordlyd bevares, og flytningen kan fortrydes i ›[mål]‹s Historik.«

Efter flytningen viser kvitteringen den **faktiske** præcisering for de flyttede begivenheder (se reglen nedenfor) og
knappen **»Vis ›[mål]‹«**. Er kildestedet slettet (svaret `slettet_relativt` er
ikke tomt), vælges målet automatisk.

Er »Brugt af« afkortet (»Viser de første 500 af M fakta«), kan kun de viste vælges; teksten siger det.

### Låste steder

Et sted, som en 7b-import har skrevet med åbent fortrydelsesvindue (`laast_7b`), får knapperne slået fra med den
eksisterende tekst »Låst: ny import kan stadig fortrydes«. En navneform eller et faktum kan være låst, uden at stedet er
det (`red_sted_navneformer` og `red_sted_brug` har ikke et låsefelt, og databasen ændres ikke); skærmen viser så
writerens `PLACE_7B_LAAST` som fejltekst.

### Regel for forhåndsvisning og kvittering (sammenlægning og flytning)

Writerne afgør den endelige detalje efter regler, der afhænger af begge steders navneformer, deres koblinger og
markeringer. Skærmen genskaber **ikke** de regler i klienten. I stedet:
- **Før skrivning** er før/efter-linjen og »Målet har allerede navneformen med detaljen ›…‹« et bedste bud ud fra målets
  og kildens navneformer (`red_sted_navneformer` for begge, sammenlignet på normaliseret tekst), mærket »forventet«.
- **Efter skrivning** viser kvitteringen det faktiske resultat:
  - ved **flytning** de valgte faktas detalje, læst i `fact_steddetalje` for netop de faktum-id'er: »N begivenheder har
    nu præciseringen ›Kor‹, M har ingen« (tallene er registrerede præciseringer og kan omfatte skjulte begivenheder);
  - ved **sammenlægning** målets navneformer efter skrivningen (`red_sted_navneformer(mål)`: form, detalje, antal
    begivenheder), som dækker alle flyttede fakta, også dem uden for »Brugt af«.
  Afviger resultatet fra det forventede, siger kvitteringen det. Kan resultatet ikke læses, siger kvitteringen, at
  skrivningen er gennemført, men resultatet ikke kunne vises.
- Kvitteringens knap **Fortryd** binder sig til netop dette ændringssæt: skærmen slår målets Historik op lige efter
  skrivningen og tager det nyeste sæt med operation `steder`, der er nyere end skrivningens start (writerne returnerer
  ikke sættets id). Kan sættet ikke findes entydigt, vises i stedet »Fortryd i ›[mål]‹s Historik«. Fortryd går gennem
  Historiks almindelige vej (først uden force, med dens konfliktbehandling).

Så ser redaktøren altid den reelle læserkonsekvens med det samme og kan fortryde med ét klik, også i de kanttilfælde,
forhåndsvisningen ikke rammer.

## Skrivning, svar og genindlæsning

- Nye `Change`-varianter i `web/src/data/redaktionWrite.ts`, efter mønstret for `placerSted`: `opretSted`, `retSted`,
  `sammenlaegSted`, `flytFaktaSted`, `retNavneformDetalje`. De står på alle dispatcherens lister for den slags kald
  (typen, `KRAEVER_GYLDIGT_KALD`, `IKKE_DEGRADERBAR` med etiketten »Stedredigering«, og hvad planen ellers finder i
  koden): de kan aldrig blive et forslag. Siden kører dem gennem den eksisterende `kor`/`submitChange`, så dry-run
  (»dette ville blive sendt«) og rolle virker som resten af Redaktion.
- **Struktureret fejl og svar til dialogen:** dispatcherens fejl får også `details` og `hint` med (fælles for alle
  varianter; eksisterende fejlstier uændrede ud over de to ekstra felter). `kor` giver dialogen fejlen **før**
  oversættelse (koden udledt af beskedens præfiks, fx `PLACE_DUBLET`, da `error.code` er SQLSTATE) og svaret
  `res.result`.
- **Svarfelter** (fra `schema.sql`, de samme i prod): `red_opret_sted` → `{id, ny}`; `red_ret_sted` → `{id,
  gammel_navneform_id}`; `red_sammenlaeg_sted` → `{flyttet_fakta, flyttet_godser, flyttet_boern, …, koordinat:
  {afstand_km} | null, opslag_aendret}`; `red_flyt_fakta_sted` → `{flyttet, navneform_id, slettet_relativt}`;
  `red_ret_navneform_detalje` → `{id, place_id, detalje, detalje_redaktion, antal_fakta}`.
- **Genindlæsning:** efter hver vellykket skrivning **og** hvert vellykket fortryd genindlæses arbejdslisten,
  stedregistret, »Brugt af« og Navneformer — også når det valgte sted er det samme (i dag henter `StedBrug` kun ved skift
  af sted-id, og fortryd genindlæser kun listen). Afkrydsningen i »Brugt af« nulstilles ved hver genindlæsning.
  Skrivninger og fortryd sker én ad gangen under **samme** spærre (i dag har `kor` sin egen, og Historik fortryder ad en
  separat vej).
- Ny læseadapter `hentNavneformer(placeId)` i `web/src/data/kortredaktoer.ts`. Paritetstesten skal kende de nye
  databasekald: `red_sted_navneformer` og `.from('vocab')` registreres som web-only med henvisning til #664. Skrivene går
  gennem dispatcherens dynamiske `rpc`, men deres argumentnøgler testes (også eksplicit `null` ved Fjern og ved ryddet
  forælder).
- Dialogerne bruger den eksisterende fokushåndtering `useModalFokus` (fokusfælde, Escape lukker) som
  `OpretPersonDialog`, men uden at Enter sender i sammenlægning og flytning.

## Fejltekster

Hver `PLACE_*`-kode fra writerne får en dansk sætning, der siger, hvad der skete, og hvad redaktøren kan gøre, uden
koden. Har writeren en HINT (fx ved `PLACE_DETALJE_KONFLIKT`: »Fortryd detaljeændringen på navneform N…« eller »Ret
detaljen på navneform N…«), vises den under sætningen i stedet for en fast anvisning. Mangler HINT, vises writerens
egen forklaring (beskeden uden koden) og DETAIL, så den konkrete form og årsag står der. Nævner en fejl et faktum
(fx `PLACE_7B_LAAST` på `fact` eller `fact_stedform`; i begge tilfælde er det viste id faktummets id), markeres rækken i
»Brugt af«, så den kan fravælges. De vigtigste:

| Kode | Tekst (retning) |
|---|---|
| `PLACE_DUBLET` | Der findes allerede et sted med samme navn, type og forælder. Læg dem sammen i stedet. |
| `PLACE_DETALJE_KONFLIKT` | Detaljen kan ikke forenes med en eksisterende navneform. (+ writerens HINT eller forklaring) |
| `PLACE_PLACER_MAAL_FOERST` | Stedet, der forsvinder, har et punkt eller Wikidata-ID, som målet mangler. (Fanges normalt før skrivning.) |
| `PLACE_QID_KONFLIKT` | De to steder har forskellige Wikidata-ID'er. Afklar, hvilket der er rigtigt. |
| `PLACE_HAR_HENVISNINGER` | Stedet bruges et sted, som sammenlægningen ikke kan flytte (fx et mærke). (+ listen fra DETAIL) |
| `PLACE_EFTERKOMMER` | Målet ligger under stedet, der skal forsvinde. Vælg et andet mål. |
| `PLACE_SAMME` | Vælg et andet sted end det, der lægges sammen. |
| `PLACE_TYPE_KONFLIKT` | Et sted med samme navn findes med en anden type. Vælg det, eller ret typen. |
| `PLACE_DETALJE_INGEN` | Navneformen har ingen detalje at rette. |
| `PLACE_DETALJE_FOR_LANG` | En detalje må højst have 200 tegn. |
| `PLACE_7B_LAAST` | Stedet, navneformen eller begivenheden er skrevet af en import, der stadig kan fortrydes. Fravælg den og prøv igen, eller vent. |

Resten (`PLACE_NAVN_TOMT`, `PLACE_TYPE_UGYLDIG`, `PLACE_FORAELDER_UKENDT`, `PLACE_RELATIV`, `PLACE_PARENT_CYKEL`,
`PLACE_FORAELDER_DYB`, `PLACE_FLERE_KANDIDATER`, `PLACE_DETALJE_UDEN_FORM`, `PLACE_UKENDT`, `PLACE_FOR_MANGE_FAKTA`,
`PLACE_NAVNEFORM_RELATIV`, `PLACE_FAKTA_UKENDT`, `PLACE_NAVNEFORM_UKENDT`, `PLACE_DETALJE_UDENFOR_ORDLYD`,
`PLACE_DETALJE_TOM`, `PLACE_NAVNEFORM_LAAST`) får tilsvarende sætninger i planen. `ESTATE_*`-koderne fra triggerne
dækkes allerede af den eksisterende regel.

## Kendte rester (accepteret)

- **Oprettelse kan ikke fortrydes fra Historik.** `red_opret_sted` giver ændringssættet intet subjekt, og databasen
  ændres ikke. Et fejloprettet sted rettes med »Ret navn…« eller lægges sammen med det rigtige (det har intet punkt og
  intet Wikidata-ID, så sammenlægningen spærres ikke).
- **Samtidige sessioner.** Flytningen binder ikke den forventede kilde i databasen; skærmen nulstiller udvalget ved hver
  genindlæsning, men to samtidige sessioner kan flytte et faktum videre fra et andet sted. Accepteret, så længe der er
  én redaktør (jf. CLAUDE.md om redaktør nummer to).
- **7b-lås og afkortning.** Ét 7b-låst faktum afviser hele flytningen (fejlen nævner det; fravælg det og prøv igen), og
  fakta ud over de første 500 i »Brugt af« kan ikke nås fra skærmen.
- **Importgenkendelse ved flytning og sammenlægning styres af writerne.** En navneform, der oprettes ved flytning, bruges
  altid som opslagsnøgle; en genbrugt form beholder sin status, og ved sammenlægning kan et fravalg på kildens form slå
  en matchende målform fra. Navneformlisten viser derfor »importgenkendelse fra« ved hver form med `opslag = false`, så
  den effektive status kan ses efter skrivning. Skærmen beder om bogens egen ordlyd.
- **Lande og regioner** kan oprettes og vælges som forælder, men ikke redigeres, lægges sammen eller bruges som mål her
  (de står ikke i arbejdslisten).

## Afgrænsning og levering

- Kun web (`web/src/components/kortredaktoer/`, `web/src/data/`, paritetstesten). Ingen DDL, intet prod-trin ud over
  Vercel (web går i prod ca. 3 min efter merge).
- PR'en får linjen »mobil: læsning følger med (Livsrejse og kort viser detaljen); redigering i #664«.
- Tests (vitest) for hver dialog og afsnittet Navneformer: forudfyldt detalje (begge eksempler og tomt felt), retning og
  Byt om (genberegnet forslag), ingen Enter-submit, punkt/QID-tjek før skrivning, PLACE_DUBLET-knappen, Ret/Fjern med N,
  tomt felt = Gem slået fra, Ret navn sender uændrede felter og bevarer rå type (også tom), relativt og navnløst sted,
  flyt med og uden navneform, spærring ved blandede detaljer, før/efter-linjen, genindlæsning efter fortryd, låst sted,
  kvittering med faktisk præcisering og Fortryd, »Fjern Wikidata-ID« uden punkt, fælles spærre for skrivning og
  fortryd, land/region udelukket som mål, dry-run- og live-sti for hver variant, argumentnøgler (også `null`) og
  fejltekster med HINT og uden HINT. e2e køres lokalt før
  merge efter CLAUDE.md, og resultatet skrives i PR'en.

## Afklaringer (Claudes valg 13/12, ikke projektejerens)

- Forudfyldt detalje er kun et forslag; hellere tomt end forkert.
- Låste navneformer og fakta opdages først ved skrivning (ingen låsefelt i læserne, og databasen ændres ikke).
- Flytning spærres ved blandede detaljer i udvalget i stedet for at lade redaktøren vælge én fælles præcisering: det
  kan ikke fjerne synlig tekst ved en fejl, og hovedsagen (relative steder) rammes ikke, fordi relative steder ikke har
  navneformer med detalje.
- Ved »Nyt sted« kan alle typer undtagen `relativ_henvisning` vælges; ved »Ret navn…« heller ikke `land` og `region`.
- Efter oprettelse, sammenlægning og flytning nulstilles filtre og søgning, så det valgte sted er synligt.

## Overladt til den, der bygger

Komponentopdeling og styling (følg de eksisterende i `kortredaktoer/`), præcis normalisering i stedvælgeren og i
forslaget til detalje (inden for reglen ovenfor), og om dialogerne er en fælles dialogramme eller flere.
