# Redaktionen efter arbejdet, ikke menuen — design for etape 2-5

Dato: 2026-12-22 · Status: **byggertjekket mod koden 22/12, afventer projektejerens godkendelse** · Samle-issue: #552 (rører #555, #556, #557, #781)
Afløser etape 2-5 fra 20/12. Etape 1 ([design](2026-12-20-redaktion-etape1-tillid-design.md)) er uændret.
Review-budget: 1 byggertjek af dette dokument; derefter 1 plan-review pr. etape (Opus eller Codex).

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
| **2. Personen samlet (web)** | Én side pr. person på tværs af udgaver, én retteformular, embeder med periode og kilde, ret ejerforhold | PR 1: kun web. PR 2: to nye skrivefunktioner til embeder | Reglerne lægges i `@daa/core`; skærmen følger i etape 4 |
| **3. Næste sag (web)** | Køen: uenige udgaver, samme person, forældre. Læseren ser redaktionens valg | To nye skrivefunktioner, nye roller i `vocab`, ændret visning på web og mobil | Læservisningen følger med samtidig; køen i etape 4 |
| **4. Mobil** | Samme sager som hurtige kort, »Læg til computeren«, opslag og retteformular | Intet nyt i databasen forventet | Er etapen |
| **5. Resten** | Links fra læsersiderne til redaktionen, godser og organisationer (#555), dubletter inden for samme udgave, våben, kilder, overblik | Afgøres i etapens design | Afgøres i etapens design |

Alt fra de gamle etaper 2-5, som ikke er nævnt i etape 2-4, ligger i etape 5. Intet er droppet.

## 5. Valg, der gælder på tværs

5.1-5.3 er forslag. Et ja til dette dokument godkender etapernes rækkefølge og etape 2 (afsnit 7), ikke 5.1-5.3. Etape 2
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
| Værdi | Redaktøren kan rette og afgøre tvivl uden ark og uden hjælp; læseren ser redaktionens valg |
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
  projektejeren vælger om.

### 7.2 Hvad en linje viser

- **Uden redaktionelt valg:** bogens ord, som læseren ser dem.
- **Er redaktørens egen oplysning valgt:** den vises som linjens værdi, mærket »Redaktionens oplysning«, med bogens ord
  nedenunder. Læsersiden viser den i dag kun i navn og leveår; uden denne regel kunne redaktøren hverken se eller rette
  sine egne tidligere rettelser.
- **Står samme oplysning i flere udgaver,** er det én linje, men hver udgave har sit eget faktum. Linjen bærer derfor en
  **liste** over, hvad der kan rettes (udgave, personrække, faktum, påstand), og stedet har sin egen liste, fordi det kan
  komme fra et andet faktum end værdien.
- **Embeder** samles, når embedets navn (rolle, organisation og »nævnt som«) og periode er ens, som hos læseren. Ellers står de
  hver for sig med udgavens navn. Siden gætter ikke på, at to næsten ens embeder er det samme.
- **Godser** samles som hos læseren (`godserTilVisning`): ét gods er én linje med sine perioder. Linjen bærer listen af
  ejerforhold bag sig, og »Ret« spørger hvilket, når der er flere.

### 7.3 »Hvad er galt?« ved fakta

| Svar | Hvad der sker | Bruger |
|---|---|---|
| **Vi har læst bogen forkert** | Afskriften rettes på stedet; originalen gemmes. Står oplysningen i flere udgaver, vælges bogen først | `red_ret_ocr_paastand`, eller kvalitetsarkets `red_ret_ocr_felt`, hvor arket dækker personen. Formularen vælger selv |
| **Jeg har en bedre oplysning** | Ny påstand med kilde; de gamle bliver stående. Er linjen »Begge udgaver«, lægges den på den nyeste udgaves person | `red_edit_oplysning` på den påstand, der er **valgt** nu, og ikke den viste. Kun da følger valget med |
| **Stedet er forkert** | Vælg det rigtige sted | den nuværende »Skift sted«; har stedet en præcisering, linker den som i dag til Steder |
| **Udgaverne er uenige** | Vælg, hvem redaktionen følger | **Kommer i etape 3.** Etape 2 viser uenigheden på linjen |

- **Når »læst forkert« ikke kan bruges** (redaktørens egen oplysning, eller en påstand uden præcis én bog som kilde), står
  svaret gråt med grunden i én sætning. Har oplysningen både tekst og dato, vælges den ene; der rettes én ad gangen.
- **Kilden** til en bedre oplysning er påkrævet og vælges med det nuværende kildefelt, også »bogens ord / min
  vurdering« uden standard (beslutningen 1/12, #389).
- **Tomme felter** hedder »Tilføj« og bruger samme formular uden »Hvad er galt?« (`red_opret_fakta`). Oplysningen lægges altid
  på den nyeste udgaves person. Lå den på den ældre, ville læseren ikke se den, når den nyeste udgave er valgt.
- **Leveårene ved navnet** kommer samlet fra én udgave (beslutningen 24/11). Det giver to kanter i etape 2:
  - Har kun den ældre udgave en fødsels- eller dødsdato, fjerner en tilføjelse på den nyeste den ældres årstal fra navnet. Det
    gælder 3 personer i prod (målt 22/12). Formularen siger det, før der gemmes.
  - En rettelse af en dato, der kun står i den ældre bog, ændrer ikke altid leveårene. Kvitteringen siger, om de ændrede sig.
  - Etape 3's design afgør, om reglen skal ændres; 5.2 dækker i dag kun valg mellem udgaver, der begge har en dato.
- Gem, kvittering, »Fortryd«, ugemt-advarsel og beskyttelse ved brugerskift er etape 1's dele. Hvert svar er ét
  kald og ét ændringssæt.

### 7.4 Embeder og godser (PR 2, med databaseændring)

I dag kan embeder tilføjes uden kilde og periode, og de kan ikke rettes. To nye funktioner, kun for redaktører:

| | Regel |
|---|---|
| **Tilføj embede** | Organisation, rolle, periode og kilde. Bogens ordlyd kræves som ved ejerforhold. Rollen er fritekst med forslag fra de eksisterende. Perioden må mangle årstal (»s.å.«, »s.m.«). Afløser den gamle knap, som gemmer uden kilde |
| **Ret: læst forkert** | Rolle og periode rettes; bogens citation følger med. Gælder den valgte bog |
| **Ret: bedre oplysning** (kræver ja, 7.7) | Rolle og periode med egen kilde. Gælder **alle** udgavers rækker i linjen, i ét ændringssæt; ellers ville læseren se både det gamle og det nye embede |
| **»Nævnt som«** | Et valg i formularen. Funktionen holder `period_type` i takt med den valgte påstand, som #530 har udskudt til netop denne formular |
| **Embeder uden kilde** | Findes ikke i prod (målt 22/12). Webbens gamle knap afløses; mobilens tilføjelse uden kilde skjules i samme PR, hvis den findes. »Ret« afviser et embede uden kilde med en forklaring |
| **Fjern** (kræver ja, 7.7) | Et embede, redaktøren selv har tilføjet, kan trækkes tilbage som et ejerforhold (etape 1, 3b): påstanden er uforanderlig, og `private.relationers_oprindelse` genkender også den nye funktion ud fra loggen. Bogens embeder forbliver spærret |

- Bogens påstande ændres aldrig; en rettelse er en ny påstand oven på.
- **Roller er i dag fritekst** (215 forskellige, ingen i `vocab`), selv om invariant 9 siger kontrolleret vokabular. Etape 2
  ændrer ikke på det og gør det ikke værre: forslagene kommer fra de roller, der findes. Oprydningen tages i etape 5.
- **Forkert organisation kan ikke rettes i etape 2.** Det tages med organisationerne i etape 5.
- **Godser:** »Ret« får knap til den funktion, der allerede findes (`red_ret_ejerforhold`: rolle og periode, »læst forkert«).
  »Tilføj« linker til godsets side, hvor kilden skrives (#749).
- `relationers_oprindelse` ændres, så dens tjek i `db-verify.sql` følger med. De to nye funktioner føjes til
  de tre `red_*`-lister (`db-rls.sql`, `db-verify.sql`, ACL-blokken i `db-migrations.sql`) og til historikkens regler, så de
  vises og kan fortrydes.

**PR 1** (kun web) viser embeder og godser uden »Ret« og linker til den gamle skærm for at tilføje. **PR 2**'s databaseblok
køres i prod efter grøn CI og før merge.

### 7.5 Teknik

- Ny kode i egne filer under `web/src/redaktion/` og ikke i `Redaktion.tsx`, som kun får ruten og linket.
- `@daa/core` får en ren funktion, der bygger linjerne i 7.2 oven på `byggUdgaveFakta`. Læsernes output må ikke ændre sig;
  det nye er en tilføjelse.
- To læsninger pr. person: `public_person_facts` (det, læseren ser; giver redaktøren også levende og ikke-publicerede) og
  redaktionens evidenslæsning for alle personens rækker. Kun den sidste siger, om en påstand er importeret eller redaktørens.
- Personens rækker findes med de afklarede `samme_som`-links. Kan gruppen ikke foldes entydigt, vises én række ad gangen
  med en forklaring. Ingen nye grants til læsere.

### 7.6 Færdigbevis

1. Kernetests med opdigtede personer: én udgave; enige og uenige udgaver; »Kun i«; markeret post; redaktørens egen
   oplysning valgt; samme oplysning på to fakta; fem rækker. Hver linje peger på de rigtige mål.
2. Web-tests: hvert svar kalder den rigtige funktion med den rigtige påstand, og intet kald sker uden »Gem«. **To
   rettelser efter hinanden af samme oplysning: den sidste gælder.** En tilføjet død
   ses, når den nyeste udgave er valgt, og formularen advarer, når den ældres årstal forsvinder fra navnet.
3. Læserens og mobilens nuværende tests er uændrede og grønne.
4. PR 2: databasetest af adgang, kildekrav, uændret bogtekst, »nævnt som«, tilbagetrækning kun af egne embeder, begge udgaver i ét sæt, historik
   og fortrydelse; test af opgradering fra prods version.
5. Projektejeren gennemfører »ret en person efter bogen« og »tilføj et embede« i preview, i computer- og telefonbredde.

»mobil:«-linjen i PR'erne: reglerne ligger i `@daa/core`; skærmen følger i etape 4 (issue oprettes ved etape 2's start).

### 7.7 Følger af et ja til etape 2

To ting ved embeder ændrer noget, projektejeren tidligere har afgjort eller læseren kan se:

1. **En bedre oplysning om et embede erstatter det viste i alle udgaver.** Læseren ser derefter kun det rettede. Bogens ord ligger
   stadig i databasen, i biografien og i historikken. Uden dette ville embedet stå to gange.
2. **Redaktøren må fjerne embeder, redaktøren selv har tilføjet.** Beslutningen 20/12 gælder kun ejerforhold og udvides.

Begge skrives i `docs/decisions.md` efter ja og bygges først i PR 2.

## 8. Overladt til byggeren

Komponentopdeling, præcise navne på filer og funktioner, tekster i fejl og kvitteringer (almindeligt dansk, ingen id'er), og hvordan de
genbrugte dele trækkes ud af `Redaktion.tsx`, så længe den gamle skærm opfører sig uændret.

## 9. Mine valg undervejs

Truffet af mig og ikke af projektejeren; ret dem gerne:

- Embeder får kilde og periode, og ejerforhold kan rettes, allerede i etape 2 (før: etape 4), fordi skitsen viser det, og fordi personen ellers kun kan rettes halvt.
- Links fra læsersiderne flyttes til etape 5. De er nyttige, men gør ikke selve arbejdet lettere.
- En linje viser redaktørens egen oplysning, når den er valgt, med bogens ord nedenunder. Gælder kun redaktionens side.
- »Tilføj«, og en bedre oplysning på en linje fra begge udgaver, lægges på den nyeste udgaves person.
- »Ret« ved godser gælder rolle og periode (»læst forkert«); et nyt gods tilføjes fortsat fra godsets side.
- Et embedes organisation kan først rettes i etape 5, og rollerne ryddes først op dér.
- Navneforskelle er ikke sager fra start.
- Den gamle personskærm er standard, til projektejeren selv skifter.
