# Redaktionen efter arbejdet, ikke menuen — design for etape 2-5

Dato: 2026-12-22 · Status: **udkast, afventer projektejerens godkendelse** · Samle-issue: #552 (rører #555, #556, #557, #781)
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
| **2. Personen samlet (web)** | Én side pr. person på tværs af udgaver, én retteformular, embeder med periode og kilde | PR 1: kun web. PR 2: to nye skrivefunktioner til embeder | Reglerne lægges i `@daa/core`; skærmen følger i etape 4 |
| **3. Næste sag (web)** | Køen: uenige udgaver, samme person, forældre. Læseren ser redaktionens valg | To nye skrivefunktioner, nye roller i `vocab`, ændret visning på web og mobil | Læservisningen følger med samtidig; køen i etape 4 |
| **4. Mobil** | Samme sager som hurtige kort, »Læg til computeren«, opslag og retteformular | Intet nyt i databasen forventet | Er etapen |
| **5. Resten** | Links fra læsersiderne til redaktionen, godser og organisationer (#555), dubletter inden for samme udgave, våben, kilder, overblik | Afgøres i etapens design | Afgøres i etapens design |

Alt fra de gamle etaper 2-5, som ikke er nævnt i etape 2-4, ligger i etape 5. Intet er droppet.

## 5. Valg, der gælder på tværs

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

Mekanismen bygges først i etape 3 og efterprøves dér på en prod-tro kopi.

### 5.2 Hvad læseren ser (KRÆVER PROJEKTEJERENS JA)

Beslutningen fra 12/11 siger, at redaktionens valg kun ses i navnet øverst og uden markering. Skitserne viser noget andet.
Forslag, der ændrer den beslutning fra etape 3:

- Bogens egne ord står uændret i fakta-blokken, også når redaktionen følger den anden bog.
- Under linjen står **»Redaktionen følger DAA 1939«**. Har redaktøren en bedre oplysning, står der
  **»Redaktionens oplysning: … «** med kilde.
- **Leveårene ved navnet, stamtræet, lister og kort følger valget.** Ellers ville siden sige »følger DAA 1939: død 1741« lige
  under et navn med »–1747«. Det er en undtagelse fra reglerne om nyeste udgave (24/11 om leveår, 19/12 om steder), som
  fortsat gælder, når redaktionen ikke har valgt. Valget kan gælde fødsel og død hver for sig.
- »Lad begge stå« ændrer intet for læseren; begge bøgers ord vises som i dag.

### 5.3 Sammenligning af udgaver bliver et fast værktøj (KRÆVER PROJEKTEJERENS JA)

I dag er »Sammenlign udgaver« besluttet som midlertidig (15/11). Forslag til post i `docs/decisions.md`, som først skrives ind efter ja:

> **Sammenligning af udgaver er en fast del af redaktionen.** Den ligger i køen »Næste sag«, er ens for alle udgaver og
> nævner ingen bestemt udgave i navn eller adresse. Siden »Sammenlign udgaver« består, til køen dækker den, og fjernes så
> efter særskilt ja. Beslutningen 2026-11-15 om midlertidig legacy-afvikling er dermed afløst.

### 5.4 »Samme person?« får ingen ny vej

Køen er en visning oven på de veje, der findes: kandidaterne fra matcheren i `@daa/core` (`matchUdgaver`) med svarene
`red_samme_som` / `red_ikke_samme_som`, og kildepersonaernes kø med `red_afgoer_source_persona`. Køen
skriver aldrig en identitet selv og ændrer ikke, hvad der foreslås. Den ældre udgaves person foldes fortsat ind i den nyere.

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
EMBEDER    Amtsforvalter, 1730–47   Ret  + Tilføj     │ [Gem] [Annuller]      │
GODSER     Ejer af Lyngholt         Ret  + Tilføj     └───────────────────────┘
HISTORIK   …                                          Bøgernes egne ord: …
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

### 7.2 »Hvad er galt?«

| Svar | Hvad der sker | Bruger |
|---|---|---|
| **Vi har læst bogen forkert** | Afskriften rettes på stedet; originalen gemmes. Er oplysningen i flere udgaver, vælges bogen først | `red_ret_ocr_paastand`, eller kvalitetsarkets `red_ret_ocr_felt` for navn, fødsel og død, hvor arket dækker personen. Formularen vælger selv; redaktøren ser kun én vej |
| **Jeg har en bedre oplysning** | Ny påstand med kilde; den gamle bliver stående. Kilden er påkrævet: en bog med side eller fritekst | `red_edit_oplysning` på netop den viste påstand |
| **Stedet er forkert** | Vælg det rigtige sted. Vises kun, når oplysningen har et sted | den nuværende dialog »Skift sted« |
| **Udgaverne er uenige** | Vælg, hvem redaktionen følger | **Kommer i etape 3.** I etape 2 vises uenigheden på linjen, men svaret mangler i formularen |

- Er bogens oplysning tom, hedder knappen »Tilføj« og fører til samme formular uden »Hvad er galt?«. Den nye oplysning
  lægges på nyeste udgaves person med `red_opret_fakta`.
- En oplysning, der er redaktørens egen, kan ikke være læst forkert. Så vises kun de andre svar.
- Er en oplysning »Kun i DAA 1939«, rettes den på 1939's række. Formularen siger, hvilken bog der rettes i.
- »Jeg har en bedre oplysning« ændrer navn, fødsel og død øverst på siden og i lister, som i dag. At læseren også
  kan se den i fakta-blokken, hører til 5.2 og etape 3. Kvitteringen siger det i etape 2, så redaktøren ikke leder efter den.
- Gem, kvittering, »Fortryd«, ugemt-advarsel og beskyttelse ved skift af bruger er etape 1's dele og genbruges.

### 7.3 Embeder (PR 2, med databaseændring)

Embeder kan i dag tilføjes uden kilde og kan ikke rettes. Ejerforhold har begge dele (`red_tilfoej_ejerforhold`,
`red_ret_ejerforhold`), og embeder får samme form:

- **Tilføj:** organisation, rolle, periode, kilde og side. Kilden er påkrævet.
- **Ret:** ny påstand oven på den gamle; bogens ordlyd og citation røres ikke.
- Funktionerne er kun for redaktører, åbner ændringssæt med personen som subjekt, og historik og »Fortryd« kender dem.
  De føjes til de tre `red_*`-lister (`db-rls.sql`, `db-verify.sql`, ACL-blokken i `db-migrations.sql`).
- Vises embedet i begge udgaver, rettes det i den udgave, linjen kommer fra.

PR 1 kan merges uden PR 2; indtil da linker »Ret« ved embeder til den gamle skærm. PR 2's databaseblok køres i prod
efter grøn CI og før merge.

### 7.4 Teknik

- Ny kode i egne filer under `web/src/redaktion/` og ikke i `Redaktion.tsx`, som kun får ruten og linket.
- `@daa/core` får en ren funktion, der samler personen til redaktøren oven på `byggUdgaveFakta`: linjer pr.
  afsnit, uenighed, »Kun i«, og for hver linje **hvad der skal rettes** (personrække, faktum, påstand, udgave). Læsernes
  output må ikke ændre sig; feltet er en tilføjelse.
- Personens rækker findes med de afklarede `samme_som`-links. Fakta hentes med `public_person_facts`, som
  giver redaktøren levende og ikke-publicerede med. Ingen nye grants.
- En gammel `samme_som`-gruppe, der ikke kan foldes entydigt, vises som i dag, en række ad gangen, med en forklaring.

### 7.5 Færdigbevis

1. Kernetests med opdigtede personer: én udgave, to udgaver enige og uenige, »Kun i«, en markeret post, redaktørens egen
   oplysning, en gruppe med fem rækker. For hver linje peger »hvad der skal rettes« på den rigtige række.
2. Web-tests: hvert svar i 7.2 kalder den rigtige funktion med den rigtige påstand, og intet kald sker uden »Gem«.
3. Læserens og mobilens nuværende tests er uændrede og grønne.
4. PR 2: databasetest af adgang, kildekrav, uændret bogtekst, historik og fortrydelse; test af opgradering fra prods version.
5. Projektejeren gennemfører »ret en person efter bogen« og »tilføj et embede« i preview, på web i computer- og telefonbredde.

»mobil:«-linjen i PR'erne: reglerne ligger i `@daa/core`; skærmen følger i etape 4 (issue oprettes ved etape 2's start).

## 8. Overladt til byggeren

Komponentopdeling, præcise navne på filer og funktioner, tekster i fejl og kvitteringer (almindeligt dansk, ingen id'er), og hvordan de
genbrugte dele trækkes ud af `Redaktion.tsx`, så længe den gamle skærm opfører sig uændret.

## 9. Mine valg undervejs

Truffet af mig og ikke af projektejeren; ret dem gerne:

- Embeder får kilde og periode allerede i etape 2 (før: etape 4), fordi skitsen viser det, og fordi personen ellers kun kan rettes halvt.
- Links fra læsersiderne flyttes til etape 5. De er nyttige, men gør ikke selve arbejdet lettere.
- Navneforskelle er ikke sager fra start.
- Den gamle personskærm er standard, til projektejeren selv skifter.
