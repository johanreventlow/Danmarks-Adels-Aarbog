# Redaktionen efter arbejdet, ikke menuen — design for etape 2-5

> **23/12:** Rækkefølgen i afsnit 4 og forslagene 5.2 og 5.3 er afløst af
> [ét samlet interface](2026-12-23-redaktion-samlet-interface-design.md), som også oversætter etapenumrene. Afsnit 7 gælder stadig.

Dato: 2026-12-22 · Status: **godkendt af projektejeren 22/12 (etapernes rækkefølge og etape 2; ikke 5.1-5.3)** · Samle-issue: #552 (rører #555, #556, #557, #781)
Afløser etape 2-5 fra 20/12. Etape 1 ([design](2026-12-20-redaktion-etape1-tillid-design.md)) er uændret.
Review: byggertjek (Opus) og uafhængigt designreview i to runder (Fable; tre blokerende fund i alt, alle rettet). Derefter 1 plan-review pr. etape.

Dokumentet har to lag. **Paraplyen** (afsnit 1-6) fastlægger retning, etaper og de valg, der gælder på tværs.
**Etape 2** (afsnit 7) er beskrevet, så den kan planlægges. Etape 3-5 får hver sit eget korte design, før de planlægges.

Ingen kode, før etape 1's PR 3 er merget: den ændrer de samme redaktionsfiler.

## 1. Hvorfor

Redaktionen viser databasens poster. Redaktøren tænker på én person, der står i flere bøger. En gennemgang af seks
opgaver i koden (22/12) viste samme problem næsten overalt: man skal selv vide, hvilken af personens rækker man retter,
hvilket af tre ikoner der passer, og hvor der er tvivl. Uenigheder mellem udgaverne vises for læseren, men findes ikke
som en liste, redaktøren kan arbejde sig igennem.

Projektejerens ord: redaktionen »skal være betydeligt nemmere at arbejde i: redigere, kvalitetssikre, sammenligne
udgaver og påstande og samle dubletter. Web først, mobil i vid udstrækning.«

## 2. Mål

1. En rettelse begynder ved det, der er forkert, og ikke ved en databaserække. Redaktøren svarer på »Hvad er galt?«.
2. Al tvivl, der kræver et menneske, står ét sted, én sag ad gangen, og en afgjort sag kommer ikke igen uden grund.
3. Redaktør og læser ser det samme, fordi begge sider bygger på de samme regler i `@daa/core`.
4. Hurtige afgørelser, opslag og rettelser kan klares på telefonen.

**Ikke med:** forslag fra medlemmer (#128), automatisk afgørelse af hvem der har ret, en ny matcher, flere samtidige
redaktører (#397 R37B-6 skal rettes først), omlægning af genimportens ceremonier.

**Det må ikke ske:** at en bogs ord ændres eller skjules af et valg; at en fjerde vej til »samme person« opstår; at noget
virker på web og stille mangler på mobil; at et menupunkt forsvinder uden projektejerens ja.

## 3. Veje, der blev overvejet

| Vej | Fordel | Ulempe |
|---|---|---|
| **A. Nyt arbejdsbord ved siden af det gamle** (valgt af projektejeren 22/12) | Kan prøves på rigtige data med de gamle skærme som tilbagefald; reglerne kan deles med mobilen | To steder at rette i en periode |
| B. Byg de nuværende skærme om lidt ad gangen | Ét sted at rette hele vejen | `Redaktion.tsx` er én fil på ca. 300 KB; hver ændring kan ramme noget, der bruges i dag |
| C. Kun en kø, der sender til de gamle skærme | Mindst arbejde | Selve rettearbejdet bliver ikke lettere |

Retningen er vist i tre klikbare skitser, som projektejeren har sagt ja til (»Ja, de rammer«, 22/12):
[Redaktionen: tre skitser](https://claude.ai/artifact/9d6VMo85sAkQXRqXc2uEc1).

**Sådan holdes A sund:** de nye sider ligger i egne filer og deler kun data- og skrivelag med de gamle. En gammel skærm
får først en henvisning til den nye og fjernes senere i sin egen PR, når den nye kan det samme, og projektejeren har sagt ja.

## 4. De nye etaper

| Etape | Indhold | Hvad rammer prod? | Mobil |
|---|---|---|---|
| **2. Personen samlet (web)** | Én side pr. person på tværs af udgaver, én retteformular, embeder med periode og kilde, ret ejerforhold | PR 1: kun web. PR 2: to nye skrivefunktioner til embeder og en tilføjelse til den, der retter oplysninger | Reglerne lægges i `@daa/core`; skærmen følger i etape 4 |
| **3. Næste sag (web)** | Køen: uenige udgaver, samme person, forældre. Læseren ser redaktionens valg, også »bedre oplysning« om fakta og embeder | To nye skrivefunktioner, nye roller i `vocab`, ændret visning på web og mobil | Læservisningen følger med samtidig; køen i etape 4 |
| **4. Mobil** | Samme sager som hurtige kort, »Læg til computeren«, opslag og retteformular | Intet nyt i databasen forventet | Er etapen |
| **5. Resten** | Links fra læsersiderne til redaktionen, godser og organisationer (#555), dubletter inden for samme udgave, våben, kilder, overblik | Afgøres i etapens design | Afgøres i etapens design |

Alt fra de gamle etaper 2-5, som ikke er nævnt i etape 2-4, ligger i etape 5. Intet er droppet.

## 5. Valg, der gælder på tværs

5.1-5.3 er forslag. Projektejerens ja 22/12 gælder etapernes rækkefølge og etape 2 (afsnit 7), ikke 5.1-5.3. Etape 2
afhænger ikke af dem, og de gældende beslutninger (12/11, 15/11, 24/11 og 19/12) står, til etape 3's design er godkendt.

### 5.1 Et valg mellem udgaver peger på bogen og kopierer den ikke

Hver udgave af en person er sin egen række med egne fakta, og en konklusion gælder kun inden for ét faktum. I dag kan
»vi følger DAA 1939« derfor ikke gemmes. Forslaget:

- **»Følg denne udgave«** gemmes som en relation fra den nyeste udgaves person til udgaven (`person → source`), rolle
  `foelger_udgave`. **»Lad begge stå«** gemmes på samme måde med rollen `udgaver_uafgjort`.
- `relation.kvalifikator` siger, hvad valget gælder: faktatypen, om det er værdien eller stedet, og et **aftryk** af de
  udsagn, der blev sammenlignet (påstandenes id og indhold).
- Relationen får påstand, konklusion og ændringssæt som `red_marker_post` og `red_ikke_samme_som`, så »Fortryd« og historik virker.
- Passer aftrykket ikke længere, fordi en læsning er rettet, en ny udgave er kommet til, eller koblingen er fjernet, ses der
  bort fra valget, og sagen kommer igen med teksten »Er ændret, siden du afgjorde den«.

Hvorfor sådan: invariant 2 siger nye roller frem for nye tabeller, og en relation fra en person er allerede underlagt
reglen om levende. Værdien slås altid op i den valgte bog, så en senere læsefejlsrettelse slår igennem.

Fravalgt: *en »redaktørens vurdering« med henvisning til den anden bog* (kan gemmes i dag, men er en kopi, der forældes, og
vises ikke i fakta-blokken; 656 valg i prod har allerede det mærke, så det kan ikke betyde »afgjort«); *status
»omstridt«* (skjuler personens dato i lister og siger ikke, at nogen har taget stilling); *en ny tabel* (skal
klassificeres i 7b L0 og have egne adgangsregler uden at give mere).

Mekanismen bygges først i etape 3 og efterprøves dér på en prod-tro kopi. Etape 3's design skal afgøre, hvordan lister og
stamtræ ser, at et aftryk er forældet; de henter i dag ingen påstande.

### 5.2 Hvad læseren ser (FORSLAG; afgøres med etape 3's design)

Beslutningen fra 12/11 siger, at redaktionens valg kun ses i navnet øverst og uden markering. Skitserne viser noget andet.
Forslag, der ændrer den beslutning fra etape 3:

- Bogens egne ord står uændret i fakta-blokken, også når redaktionen følger den anden bog.
- Under linjen står **»Redaktionen følger DAA 1939«**. Har redaktøren en bedre oplysning, står der
  **»Redaktionens oplysning: … «** med kilde.
- **Leveårene ved navnet, stamtræet, lister og kort følger valget.** Ellers ville siden sige »følger DAA 1939: død 1741« lige
  under et navn med »–1747«. Det er en undtagelse fra reglerne om nyeste udgave (24/11 om leveår, 19/12 om steder), som
  fortsat gælder, når redaktionen ikke har valgt. Valget kan gælde fødsel og død hver for sig.
- »Lad begge stå« ændrer intet for læseren; begge bøgers ord vises som i dag.

### 5.3 Sammenligning af udgaver bliver et fast værktøj (FORSLAG; afgøres med etape 3's design)

I dag er »Sammenlign udgaver« besluttet som midlertidig (15/11). Forslag til post i `docs/decisions.md`, som først skrives ind efter ja:

> **Sammenligning af udgaver er en fast del af redaktionen.** Den ligger i køen »Næste sag«, er ens for alle udgaver og
> nævner ingen bestemt udgave i navn eller adresse. Siden »Sammenlign udgaver« består, til køen dækker den, og fjernes så
> efter særskilt ja. Beslutningen 2026-11-15 om midlertidig legacy-afvikling er dermed afløst.

### 5.4 »Samme person?« får ingen ny vej

Køen er en visning oven på de veje, der findes: kandidaterne fra matcheren i `@daa/core` (`matchUdgaver`) med svarene
`red_samme_som` / `red_ikke_samme_som`, og kildepersonaernes kø med `red_afgoer_source_persona`. Køen
skriver aldrig en identitet selv og ændrer ikke, hvad der foreslås. Den ældre udgaves person foldes fortsat ind i den nyere.

De to veje bliver ikke begge permanente. Det faste er **sagerne og køen** (5.3). Matcheren med `red_samme_som` er den gamle
vej for personer, der allerede er importeret hver for sig; den udvides ikke til nye udgaver. De kommer gennem kildepersonaerne
(teknisk målarkitektur, »Overgang fra legacy og parallelle workflows«). Den gamle vej kan lukkes, når alle dens kandidater har
et ja eller nej, og kildepersona-vejen kan det samme.

### 5.5 Hvad er en sag?

- **Uenige udgaver:** `byggUdgaveFakta` giver noten »skriver« eller »sted« mellem to af personens udgaver, efter at omtaler og
  markerede poster er foldet. Ikke en sammenligning af datoer i SQL. Kun fødsel, dåb, død og begravelse er med fra start;
  navne holdes ude, fordi langt de fleste forskelle er stavemåder.
- **Forældre:** kun sager uden afklaret konklusion. I dag viser listen også de afgjorte.
- **Samme person:** kandidater uden ja eller nej, og kildepersonaer uden afgørelse.

Omfanget er et skøn, til det er målt med core's regel. En forespørgsel 22/12 gav 22 fødsler og 26 dødsfald, hvor
datoerne ikke kan forenes, og 29 og 49, hvis »1741« mod en fuld dato i 1741 også tæller. Ca. 10 af 47 stedsforskelle var
ægte 19/12. **Etape 3 begynder med at måle.**

`public_person_facts` tager højst 20 personer pr. kald. Hvor køen beregnes (i klienten i bidder eller i databasen),
afgøres efter målingen i etape 3's design.

## 6. Kobling til genimportens roadmap

| Krav | Svar |
|---|---|
| Roadmapmål | Intet nyt trin; omprioriterer ikke 7b. Redaktør-værktøj under #552, som genimportens afgørelser kan bruge |
| Led i værdikæden | »Menneskelig afgørelse« og offentlig læsning med kildehenvisning |
| Slags leverance | Generel; ingen udgavenavne i overflader |
| Værdi | Redaktøren kan rette og afgøre tvivl uden ark og uden hjælp; læseren ser redaktionens valg fra etape 3 |
| Færdigbevis | De seks opgaver fra 22/12 gennemføres på den nye flade i preview af projektejeren |
| Erstatter | Etape 2: personskærmen i redaktionen. Etape 3: »Sammenlign udgaver«, forældrelisten og kildepersona-køen som særskilte indgange |

## 7. Etape 2: Personen samlet (web)

### 7.1 Hvad redaktøren ser

```
Redaktionen   Sager*  Personer                        * først i etape 3
Henrik Sølvager                      [Samlet|DAA 1939|DAA 2018-20]  [Vis som læser ↗]
LIV                                                   ┌ Ret: Død ─────────────┐
 Født      1702   Begge udgaver              Ret      │ Hvad er galt?         │
 Død       1747   Udgaverne er uenige.       Ret      │ ○ Vi har læst bogen   │
                  DAA 1939 skriver: 1741              │   forkert             │
 Begravet  Vesterholt Kirke  Kun i DAA 1939  Ret      │ ○ Jeg har en bedre    │
FAMILIE    …                                          │   oplysning           │
EMBEDER    Amtsforvalter, 1730–47   Ret° + Tilføj°    │ ○ Stedet er forkert   │
GODSER     Ejer af Lyngholt         Ret° + Tilføj ↗   │ [Gem] [Annuller]      │
HISTORIK   …        ° først i PR 2                    └───────────────────────┘
Bøgernes egne ord: …
```

- Adresse: `/redaktion/person/<id>/samlet`. Et id fra enhver af personens udgaver viser samme samlede side.
- Rækkefølgen er læserens: liv, familie, embeder, godser, biografi og billeder, historik.
- **Samlet** er nyeste udgave plus det, der kun står i de andre, mærket »Kun i DAA 1939«. De enkelte udgaver kan
  vælges for sig. Har personen kun én udgave, vises skiftet ikke.
- Bøgernes egne ord (biografierne) står ved siden af, også mens formularen er åben. På smalle skærme ligger formularen
  som et ark nederst.
- »Vis som læser« åbner den rigtige læserside. Der bygges ingen kopi af den.
- Levende, privat og ikke-publiceret vises øverst. Familie, biografi, billeder, tidslinje og minihistorier genbruger de
  nuværende dele eller får et link til den gamle skærm. Etape 2 bygger dem ikke om.
- Fra den gamle personskærm går et link »Åbn samlet«, og omvendt »Åbn den gamle visning«. Den gamle er standard, til
  projektejeren vælger om. På telefon åbner lister, søgning og »Seneste ændringer« dog den samlede side (1/1-2027, review 40 R40-11).

### 7.2 Hvad en linje viser

- **Uden redaktionelt valg:** bogens ord, som læseren ser dem.
- **Er redaktørens egen oplysning valgt:** den vises som linjens værdi, mærket »Redaktionens oplysning«, med bogens ord
  nedenunder. Læsersiden viser den i dag kun i navn og leveår; uden denne regel kunne redaktøren hverken se eller rette
  sine egne tidligere rettelser.
- **Står samme oplysning i flere udgaver,** er det én linje, men hver udgave har sit eget faktum. Linjen bærer derfor en
  **liste** over, hvad der kan rettes (udgave, personrække, faktum, påstand), og stedet har sin egen liste, fordi det kan
  komme fra et andet faktum end værdien.
- **Embeder** samles, når embedets navn (rolle, organisation og »nævnt som«) og periode er ens, som på web hos læseren.
  Ellers står de hver for sig med udgavens navn. I dag er det uden virkning: alle 506 embeder kommer fra DAA 2018-20, og ingen
  person har embeder på flere rækker (målt 22/12). De 34 historiske begivenheder på personer vises uden »Ret«.
- **Godser** viser **alle** ejerforhold fra alle personens udgaver, ét gods pr. linje med udgavens navn. Læseren ser kun
  ejer, medejer og panthaver i den valgte udgave; resten (forpagter, lejer, »ikke et gods«) er her mærket »Vises ikke for
  læserne«. Ellers ville en rettelse fra ejer til forpagter få linjen til at forsvinde for redaktøren. »Ret« spørger, hvilket
  ejerforhold det gælder, når der er flere.
- **Omstridte linjer og linjer uden et valg** får intet »Ret«, men et link til den gamle skærm. Der findes ingen i prod (målt 22/12).

### 7.3 »Hvad er galt?« ved fakta

| Svar | Hvad der sker | Hvad læseren ser bagefter | Bruger |
|---|---|---|---|
| **Vi har læst bogen forkert** | Afskriften rettes på stedet; originalen gemmes. Står oplysningen i flere udgaver, vælges bogen først | Den rettede tekst | `red_ret_ocr_felt` eller `red_ret_ocr_paastand`, se nedenfor |
| **Jeg har en bedre oplysning** | Ny påstand med kilde; bogens bliver stående | **Kun ændringen i navn og leveår øverst. Andre oplysninger er uændrede for læseren indtil etape 3** | `red_edit_oplysning` på den påstand, der er **valgt** nu, og ikke den viste |
| — fødsel eller død, der kun står i den ældre bog | Ny oplysning på den nyeste udgaves person; den ældres bliver stående | Oplysningen med kilde i fakta-blokken og i leveårene; den ældre bogs ord står fortsat som dens | `red_opret_fakta` |
| **Stedet er forkert** | Vælg det rigtige sted | Det nye sted | den nuværende »Skift sted«; har stedet en præcisering, linker den til Steder |
| **Udgaverne er uenige** | Vælg, hvem redaktionen følger | Afgøres i etape 3 | **Kommer i etape 3.** Etape 2 viser uenigheden på linjen |
| **Tilføj** (tomt felt) | Ny oplysning med kilde | Oplysningen med kilde, når den nyeste udgave er valgt | `red_opret_fakta`, også for fødsel og død |

**Bedre oplysning.** At læseren ikke ser den i fakta-blokken, er dagens regel (12/11: blokken viser bogens ord) og ændres ikke
i etape 2. Men den må ikke være skjult for redaktøren:

- Formularen siger det **før** »Gem«, og kvitteringen gentager det: »Læserne ser den i leveårene«, »Læserne ser den på
  siden og i leveårene« eller »Læserne ser den ikke endnu«.
- **Kilden** er påkrævet og vælges med det nuværende kildefelt, også »bogens ord / min vurdering« uden standard (1/12, #389).
  Kravet håndhæves i formularen; databasen tager imod uden.
- Vælges **samme udgave og »bogens ord«**, er det i virkeligheden en læsefejl: rettelsen ville stå for læseren som bogens egne
  ord ved siden af den gamle læsning. Formularen sender derfor videre til »Vi har læst bogen forkert«. Er den vej
  lukket, står grunden der med et link til den gamle skærm.
- **Rettes redaktørens egen oplysning igen,** erstatter den nye den gamle. I dag bliver den første liggende, og læseren ser den
  under »Andre udsagn«, mens den gældende er skjult. Løsningen er en tilføjelse til `red_edit_oplysning` i PR 2: den kan i samme
  ændringssæt fjerne den påstand, den erstatter, når den er redaktørens egen (`uforanderlig = false`) og ikke er mærket »bogens
  ord« (`citation.kvalitet = 'primær'`; ikke `udgavens_ord`, som også er sand for ældre rettelser med fritekstkilde). Er den
  mærket sådan, gemmes rettelsen uden at fjerne noget, for så er den en anden bogs ord. Fjernelsen vælges med en ny parameter,
  der er slået fra som standard, så den gamle webskærm og mobilen er uændrede. Funktionen tager da samme lås som
  `red_slet_oplysning`. Historikken viser, at oplysningen er rettet, og den gamle værdi kommer igen ved »Fortryd«. En gammel dato
  kan læses i historikken; en gammel tekst kan ikke, fordi historikken kun viser tekster, der stadig findes. Til PR 2 er i prod, retter PR 1 kun
  bogens oplysninger og linker til den gamle skærm for redaktørens egne.
- **Hvilken person?** Står linjen i begge udgaver, eller er det fødsel eller død, lægges den på den nyeste udgaves person; har
  den ingen sådan oplysning, tilføjes den dér. Ellers når den aldrig leveårene ved navnet. Andre oplysninger »Kun i« den ældre bog
  rettes på den ældres række.
- Formularen læser linjen igen lige før »Gem« og stopper, hvis valget er ændret i en anden fane. Databasen tjekker det ikke
  selv; det er en kendt rest med én redaktør.

**Læst forkert.** For navn, fødsel og død henter formularen personens række i kvalitetsarket (`red_person_grid_udsnit`).
Dækker arket netop den påstand, bruges `red_ret_ocr_felt`; ellers `red_ret_ocr_paastand`. Svaret er gråt med grunden i én
sætning ved redaktørens egen oplysning og ved en påstand uden præcis én bog som kilde. En tredje grund, at rettelsen bryder en
bekræftet binding til bogen, kan først ses, når der gemmes, og vises som en almindelig fejl. Har oplysningen både tekst og dato,
rettes én ad gangen.

**Stedet er forkert.** Peger flere udgavers fakta på samme forkerte sted, flyttes de samlet. Formularen viser dem med flueben, så
en udgave kan holdes ude. Flyttes kun den ene, ville rettelsen selv skabe en uenighed.

**Tilføj** lægges altid på den nyeste udgaves person. Lå den på den ældre, ville læseren ikke se den, når den nyeste er valgt.
Den laver altid et nyt faktum. `red_upsert_fakta` må ikke bruges her: er feltet tomt, fordi en oplysning er trukket tilbage (fx
mandens dødsdato hos hustruen), ville den genåbne den gamle, og læseren ville se den forkerte dato som bogens ord.

**Leveårene ved navnet** kommer samlet fra én udgave (24/11). Det giver to kanter i etape 2:

- Har kun den ældre udgave et årstal, og får den nyeste sin første dato, forsvinder den ældres årstal fra navnet. Det gælder det
  andet årstal, men også fx en dateret begravelse eller dåb. Formularen siger det, før der gemmes. Det kan ske for 9 personer (målt 22/12 på visningsfelterne; hos alle 9 har den ældre kun det ene årstal).
- Kvitteringen siger, om leveårene ændrede sig.
- Etape 3's design afgør, om reglen skal ændres; 5.2 dækker kun valg mellem udgaver, der begge har en dato.

Gem, kvittering, »Fortryd«, ugemt-advarsel og beskyttelse ved brugerskift er etape 1's dele. Hvert svar er ét kald og ét
ændringssæt.

### 7.4 Embeder og godser (PR 2, med databaseændring)

I dag kan embeder tilføjes uden kilde og periode, og de kan ikke rettes. To nye funktioner, kun for redaktører:

| | Regel |
|---|---|
| **Tilføj embede** | Organisation, rolle, periode, kilde og bogens ordlyd, som `red_tilfoej_ejerforhold`. Lægges på den nyeste udgaves person. Rollen er fritekst med forslag fra de eksisterende. Perioden er tom eller indeholder et årstal: »s.å.« peger på embedet lige før, og det nye står sidst. Findes samme embede med samme kilde, sker der intet |
| **Ret: læst forkert** | Rolle og periode rettes i ét embede; bogens citation følger med, som `red_ret_ejerforhold`. »s.å.« og »s.m.« er tilladt |
| **»Nævnt som«** | Et valg i begge formularer, som både kan sættes og fjernes. Påstandens `date_qualifier` og relationens `period_type` skrives sammen, som #530 har udskudt til netop denne formular |
| **Fjern** | Kun et embede, redaktøren selv har tilføjet, som et ejerforhold (etape 1, 3b): påstanden er uforanderlig, og `private.relationers_oprindelse` genkender også den nye funktion ud fra loggen. Bogens embeder forbliver spærret |
| **Bedre oplysning** | **Ikke i etape 2.** Læserne ser embeder uden kilde, så en bedre oplysning ville erstatte bogens ord uden, at det kunne ses. Den kommer med etape 3, hvor læserens visning af redaktionens oplysninger afgøres |

Begge funktioner:

- skriver en ny påstand og opdaterer `relation.rolle`, `periode_raw` og `period_type` i samme ændringssæt; det er de felter, læseren ser.
  Bogens påstand ændres aldrig;
- får den forventede nuværende tilstand med ved »Ret« og afviser, hvis den er ændret, og tager låse som `red_ret_ejerforhold`;
- skriver kun id'er i ændringssættets tekst. Rollen er fritekst, og personsletningen ser ikke den tekst;
- afviser et embede uden kilde med en forklaring (findes ikke i prod, målt 22/12).

**De gamle knapper.** Webbens afløses. Mobilens »+ Tilføj hverv« gemmer også uden kilde og erstattes i samme PR af teksten
»Tilføjes på web med kilde«, til etape 4 giver mobilen formularen. `red_tilfoej_relation` lukkes ikke i databasen for
organisationer, før mobilen er med; indtil da kan en ældre telefonudgave stadig bruge den. Kendt rest.

- **Roller er i dag fritekst** (215 forskellige, ingen i `vocab`), selv om invariant 9 siger kontrolleret vokabular. Etape 2
  ændrer ikke på det: forslagene kommer fra de roller, der findes. Oprydningen tages i etape 5.
- **Forkert organisation kan ikke rettes i etape 2.** Det tages med organisationerne i etape 5.
- **Godser:** »Ret« bruger databasefunktionen `red_ret_ejerforhold` (rolle og periode, »læst forkert«), som ingen skærm kalder i
  dag; kaldet og dets fejltekster er nyt i webbens skrivelag. »Tilføj« linker til godsets side, hvor kilden skrives (#749).
- `relationers_oprindelse` ændres, så dens tjek i `db-verify.sql` følger med. De to nye funktioner føjes til
  de tre `red_*`-lister (`db-rls.sql`, `db-verify.sql`, ACL-blokken i `db-migrations.sql`) og til historikkens regler, så de
  vises og kan fortrydes. `red_edit_oplysning` får ny signatur: den gamle droppes, og dens linjer i de samme lister opdateres.

**PR 1** (kun web) viser embeder og godser uden »Ret« og linker til den gamle skærm for at tilføje. **PR 2**'s databaseblok
køres i prod efter grøn CI og før merge.

### 7.5 Teknik

- Ny kode i egne filer under `web/src/redaktion/` og ikke i `Redaktion.tsx`, som kun får ruten og linket.
- `@daa/core` får en ren funktion, der bygger linjerne i 7.2. Den ligger i `editionFacts.ts`, fordi `byggUdgaveFakta` fjerner id'erne
  fra det, den giver læserne. Læsernes output må ikke ændre sig; det nye er en tilføjelse.
- To læsninger pr. person: `public_person_facts` og redaktionens evidenslæsning for alle personens rækker. Kun den sidste siger,
  om en påstand er importeret eller redaktørens, og den viser også tilbagetrukne. Kvalitetsarkets række hentes først, når
  »læst forkert« åbnes.
- Webbens regel for at samle ens embeder flyttes uændret til `@daa/core`. Mobilens læser samler ikke i dag og ændres ikke her;
  det har ingen virkning på de nuværende data og tages i etape 4.
- »Vis som læser« viser redaktørens udsyn: levende, private og ikke-publicerede ses, selv om gæster ikke ser dem. Det står ved
  linket for sådanne personer.
- Personens rækker findes med læserens egen regel (`resolveSameAs`), og »den nyeste udgaves person« er den række, de andre foldes
  ind i. Kan gruppen ikke foldes entydigt, vises én række ad gangen
  med en forklaring. Ingen nye grants til læsere.

### 7.6 Færdigbevis

1. Kernetests med opdigtede personer: én udgave; enige og uenige udgaver; »Kun i«; markeret post; redaktørens egen
   oplysning valgt; samme oplysning på to fakta; fem rækker. Hver linje peger på de rigtige mål.
2. **Kernetest af, hvad læseren ser efter hvert svar i 7.3** (fakta-blok og leveår), for en person med én og med to udgaver, før og
   efter »Fortryd«. Rettes samme oplysning to gange, står den første ingen steder. En tilføjet død ses, når den nyeste udgave er valgt,
   også når en forkert død tidligere er trukket tilbage; den gamle må ikke komme frem. Fødsel eller død kun i den ældre bog er med.
3. Web-tests: hvert svar kalder den rigtige funktion med den rigtige påstand; intet kald sker uden »Gem«; teksten om, hvad læserne
   ser, passer til svaret; formularen advarer, når den ældres årstal forsvinder fra navnet; begge veje for »læst forkert«. Én
   Playwright-test af hele vejen fra linje til kvittering.
4. Læserens og mobilens nuværende tests er uændrede og grønne, bortset fra det, der tester mobilens »+ Tilføj hverv«. PR 2: databasetest af adgang,
   kildekrav, uændret bogtekst, »nævnt som« sat og fjernet, afvisning ved forældet tilstand, tilbagetrækning kun af egne embeder,
   erstatning kun af redaktørens egen oplysning, historik og fortrydelse; test af opgradering fra prods version.
5. Projektejeren gennemfører »ret en person efter bogen«, »bedre oplysning« to gange på samme linje, »tilføj et embede« og »Fortryd« i
   preview på en person med to udgaver, i computer- og telefonbredde.

»mobil:«-linjen i PR'erne: reglerne ligger i `@daa/core`; skærmen følger i etape 4 (issue oprettes ved etape 2's start).

### 7.7 Godkendt med etape 2 (22/12, `docs/decisions.md`)

**Én tidligere afgørelse udvides:** redaktøren må fjerne embeder, redaktøren selv har tilføjet. Beslutningen 20/12 gælder kun
ejerforhold. Bygges i PR 2.

**En ny rettelse af redaktørens egen oplysning erstatter den gamle.** Den gamle forsvinder fra siden, men kan hentes
tilbage med »Fortryd«. Historikken viser rettelsen, men en gammel tekst (ikke en dato) kan ikke læses dér. Bøgernes ord slettes aldrig på den måde.

**Én begrænsning består til etape 3:** retter redaktøren en oplysning ud fra en bedre kilde, ser læserne det som hovedregel kun i navn og leveår. Det er
sådan i dag. Formularen siger det tydeligt, men viser det ikke for læserne.

## 8. Overladt til byggeren

Komponentopdeling, præcise navne på filer og funktioner, tekster i fejl og kvitteringer (almindeligt dansk, ingen id'er), og hvordan de
genbrugte dele trækkes ud af `Redaktion.tsx`, så længe den gamle skærm opfører sig uændret.

## 9. Mine valg undervejs

Truffet af mig og ikke af projektejeren; ret dem gerne:

- Embeder får kilde og periode, og ejerforhold kan rettes, allerede i etape 2 (før: etape 4), fordi skitsen viser det, og fordi personen ellers kun kan rettes halvt.
- Links fra læsersiderne flyttes til etape 5. De er nyttige, men gør ikke selve arbejdet lettere.
- En linje viser redaktørens egen oplysning, når den er valgt, med bogens ord nedenunder. Gælder kun redaktionens side.
- »Tilføj«, og en bedre oplysning om fødsel, død eller en linje fra begge udgaver, lægges på den nyeste udgaves person.
- »Bedre oplysning« om embeder venter til etape 3 (efter reviewet 22/12); etape 2 kan kun rette læsefejl i dem.
- En ny rettelse af redaktørens egen oplysning erstatter den gamle, som kan hentes tilbage med »Fortryd« (7.3).
- Dækker en linje flere oplysninger, som svaret kan ramme, vælger redaktøren først hvilken (tilføjet med planen 22/12).
- Et embede uden kilde kan ikke rettes; formularen siger, at det skal fjernes og tilføjes igen med kilde. Systemets egne rolleord, fx »afbildet«, afvises som rolle (tilføjet med planen 22/12).
- Mobilens »+ Tilføj hverv« lukkes, til mobilen får formularen med kilde i etape 4.
- Redaktionens godsliste viser også forpagtere, lejere og »ikke et gods«, mærket som skjult for læserne.
- »Ret« ved godser gælder rolle og periode (»læst forkert«); et nyt gods tilføjes fortsat fra godsets side.
- Et embedes organisation kan først rettes i etape 5, og rollerne ryddes først op dér.
- Navneforskelle er ikke sager fra start.
- Den gamle personskærm er standard, til projektejeren selv skifter.
