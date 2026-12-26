# Trin 7b, L2 og L3: øvrige fakta, godser og embeder som tillæg til udgivne personer

Status: **designudkast 2026-12-26.** Intet er bygget, og intet er kørt mod en database. Hver databaseændring og hver skrivning i prod kræver projektejerens særskilte ja.

## 1. Kort fortalt

De tre nye slægter står på siden med navne, datoer, familier og biografier. Deres titler, begravelser, vielsesdatoer, godser og embeder kan kun læses i
biografien. Man kan ikke søge på dem, og de står ikke på kortet eller på godsets side.

**Anbefaling:** skriv dem som to små, selvstændige importer oven på de udgivne personer, først fakta (L2) og så godser og embeder (L3). Hver kan fortrydes for
sig i 14 dage. Vejen er den, der allerede er besluttet til præsenslisterne (#883), og Bardenfleth og Ahlefeldt kan bruge den bagefter. Den bygges, når Bardenfleths
databaseændringer er inde. Bardenfleths og Ahlefeldts egne importer venter ikke på den.

**Omfang:** højst omkring 350 af bogens 1.409 forslag kan blive til oplysninger. Resten er allerede brugt, er omtaler eller bliver i biografien.

**Du skal tage stilling til tre ting** (afsnit 9): om uddannelse, bopæl, civilt erhverv og rejser skal blive i biografien, om militære grader skal stå under
»Embeder og hverv« som hos Reventlow, og om vi venter på den fælles vej. Desuden beder designet om ja til fem afvigelser fra designet fra 1/12. Senere får du ét ark
med nye godser og de få reelle tvivl.

**Vigtigst at vide:** oplysningerne kan ses af alle, så snart de skrives. Gennemsynet sker derfor i et ark og på en lokal kopi, før noget skrives i prod.

## 2. Adgangskrav

| Krav (roadmap) | Svar |
|---|---|
| 1. Roadmapmål | Trin 7b, leverance L2 og L3. Det aktive mål; rækkefølgen i roadmappet er uændret |
| 2. Led i værdikæden | Promotion → kanonisk oprettelse af fakta og relationer → publicering |
| 3. Generel / profil / legacy | Generelle skrivere og regler. Udgave, slægt, nøgler og afgørelser er data. Ingen flade får slægts- eller udgavenavn |
| 4. Værdi | Afsnit 12 |
| 5. Færdigbevis | Afsnit 11 |
| 6. Erstatter | Håndindtastning i Redaktionen og engangs-SQL efter en import (typen E6, E9). `load_daa.R`'s get-or-create af godser er allerede frosset |
| 7. Reviewbudget | Pr. leverance én Codex-runde på planen og én på diffen, som Opus afvejer; ekstra runde kun ved et HIGH-fund. Fable kun på databasedelen. Ingen bogtekst til Codex |

**Ordbrug.** »Tillæg« betyder her en import af importarten `tillaeg` fra [#883's design](2026-12-24-praesenslister-kendte-personer-design.md) (T1). Det er noget andet end
godkendelsestillægget i L1b (kædetrinnet `tillaeg`, `TILLAEG_ARTER` i `build_import_manifest.py`).

## 3. Læst i koden, og antaget

**Læst** (main `c4e686d14`; linjer i `schema.sql`, hvis intet andet står):

| Nr. | Fund | Sted |
|---|---|---|
| K1 | En udgivet import tager ikke imod flere batches: kun status `forberedt` og `delvist skrevet` (`IMPORT_STATUS_UGYLDIG`) | `private.begin_import_kerne`, 36291 |
| K2 | `fact_create` skriver kun navn, fødsel og død, afviser alt andet end en ren dato (`FACT_CREATE_HAR_STED`) og kræver, at importen selv har oprettet personen og accepteret forslaget | 34531-34700 |
| K3 | `interpretation_accept` tager kun `person.name/birth/death` og `relation.marriage`, og kun forslag fra samme import | 33736 |
| K4 | Reglerne har en CHECK: tekstpåstande kun til `navn`, `tilnavn`, `titel`, `fødsel`, `død`; strukturelle kun til `family`. `titel` og `tilnavn` har allerede en regel | 1510-1521, 1547-1550 |
| K5 | `interpretation_promotion.target_type` må allerede være `relation` | 1649 |
| K6 | En datopåstand er kun gyldigt bundet, når `date_raw` er lig hele forslagets tekst | `binding_value_matches`, 27156 |
| K7 | Fakta på en offentlig person kan læses af gæster, når de er skrevet, **undtagen** når konklusionen har status `tilbagetrukket` (§115, blokken `fakta-laeseregel`). Et faktum helt uden konklusion kan stadig læses i tabellen. Relationer har ingen sådan regel: de følger kun personen og målet | `db-rls.sql` 529-546, 591-611; `private.fakta_tilbagetrukne`, 10264 |
| K8 | `estate`, `place` og `organisation` er altid læsbare for gæster (`using (true)`) | `db-rls.sql`, 377-395 |
| K9 | Stedet står på faktummet (`fact.sted_id`), ikke på påstanden. En import må ikke ændre en række, den ikke selv skrev | 3811, 31615 |
| K10 | `red_tilfoej_ejerforhold` og `red_tilfoej_embede` skriver relation, uforanderlig påstand, konklusion og citation i ét fortrydeligt sæt og afviser dubletter pr. person, mål, rolle, periode og kilde. De stempler rækken som redaktionens | 9021, 9096, 10767 |
| K11 | `red_opret_fakta` skriver `uforanderlig=false` og ingen binding til forslaget | 10017 |
| K11a | Godkendelsen, som skriverne kræver, skal have mindst én S3-batch fra importen selv, og afgørelserne peger på den. Et tillæg til L2 eller L3 har ingen | `creation_import_godkendelse.s3_batch_ids`, 32949, 32967 |
| K12 | Dækningskontrollen tæller kun bogposter, importen selv har skrevet. Et tillæg uden egne poster får derfor 0 huller, uanset hvad det glemmer | `private.import_daekning`, 35030 |
| K13 | Nye godser og steder fra en import er låst for sammenlægning og rettelse, mens dens frist er åben (`PLACE_7B_LAAST`) | fx 4118, 8533 |
| K14 | Personsiden viser også faktatyper, den ikke kender, med typens navn som etiket og sidst på listen. Der skal ikke bygges visning for de typer, der foreslås her | `personFacts.ts` (`typeRank`), `faktaVisning.ts:19` |
| K15 | Reventlows militære grader og hofembeder er indlæst som embeder. Uden en institution i bogen er organisationen navngivet efter rollen. Civilt erhverv og uddannelse blev i biografien | `extract-prompt.md:90-92`, `load_daa.R:774, 949-952` |
| K16 | Et trin i kæden har tre dele: en læsende udvælger, et manifest med lukket payload og en skriver. Nye klasser føjes til i `build_import_manifest.py`; `run_import_chain.py` kører prøve, autorisation og skrivning; `importstart.py` sammenligner med facit fra kopien | `build_import_manifest.py:1820-1945`, `run_import_chain.py:1-95`, `importstart.py:1-90` |

**Fra dokumenter, ikke efterprøvet i databasen:** udgivelsen, tallene i prod og redaktørens rettelser (`docs/database-historik.md` §116) og forslagenes antal (`docs/superpowers/plans/7b-l1b/maalekoersel.md`).

**Antaget, skal måles eller prøves:**

- A1. Forslagene i prod er de samme som på målekopien 23/12. Kopien fik 142 personer, prod 137.
- A2. En del embedsforslag siger det samme to gange, fx et embede og udnævnelsen til det. Hvor mange er ikke målt (F8).
- A3. Relationer på en skjult person kan ikke læses af gæster. Det er læst for fakta og skal prøves for godser og embeder, før et almindeligt importløb bruger skriveren (afsnit 5.2).
- A4. Udgivelse i én transaktion er prøvet på SQL-niveau i #883, ikke gennem `apply_reimport.R` og ikke med godser.

## 4. Omfang

Målt på kopien 23/12. Det er **forslag, ikke rækker, der kan skrives**: nogle hører til poster uden person, og andre gentager hinanden.

| Gruppe | Prædikater (antal) | I alt | Hvad sker der |
|---|---|---:|---|
| Skrevet i L1b | navn 140, død 37, fødsel 29 | 206 | Færdigt, bortset fra op til 6 datoer: prod fik 27 fødsler og 33 dødsfald |
| Brugt som grundlag | børn 24, forældre 14, `event.marriage` 49 | 87 | Vielsernes **dato og sted** mangler og tages i L2 |
| L2-kategorier i designet fra 1/12 | se nedenfor | 169 | 85 i L2, 56 flyttes til embeder i L3, 28 bliver i biografien |
| Godser og embeder | ejerskab 50, erhvervelse 12, embede 22, hofembede 19, udnævnelse 49, afsked 6 | 158 | L3 |
| Omtaler | sted 374, gods 87, organisation 34 | 495 | Bliver aldrig til fakta. Bruges kun til at slå navne op |
| L4 | henvisninger 62, indledning 18, overskrift 1, personomtaler 213 | 294 | Uden for dette design |
| **I alt** | | **1.409** | |

**De 169 og de 49 vielser, foreslået fordeling:**

| Kategori | Antal | Bliver til | Databasen i dag |
|---|---:|---|---|
| Titel, tilnavn | 30 + 3 | Faktum | Regel findes; skriveren mangler (K2, K4) |
| Floruit, begravelse, dåb, dekoration | 31 + 8 + 4 + 2 | Faktum | Regel og CHECK mangler |
| Vielse: dato og sted | 49 | Faktum på familien | Regel og skriver mangler |
| Adling, adelsnavn | 3 + 4 | Faktum på person hhv. linje | Værdien er et objekt, som reglerne ikke tager. **Skrives med de eksisterende `red_*`-funktioner**, se 5.4 |
| Grad, militærtjeneste | 36 + 20 | Embede i L3 (spørgsmål 2) | Som Reventlow (K15) |
| Uddannelse, bopæl, civilt erhverv, rejse, navnevariant | 8 + 7 + 5 + 4 + 4 | Bliver i biografien (spørgsmål 1) | Får en navngiven grund. Invariant 6 |
| **Steder på fødsel og død** | højst 6 | Se 6.3 | Tre er skrevet af redaktøren bagefter |

Dermed er loftet **85 fakta og 49 vielser i L2** og **62 ejerforhold og 152 embeder i L3**, plus op til 6 datoer. Det rigtige tal bliver lavere (A2). Bisættelse, skilsmisse,
dødsårsag, klosterindgang og fødenavn har 0 forslag. De bygges ikke nu, men når en bog har dem. Designet fra 1/12 ville afprøve dem på opdigtede
data; det udelades, fordi skriveren ellers bygges uden et rigtigt eksempel.

## 5. Løsning

### 5.1 Valg af vej

| Vej | Vurdering |
|---|---|
| Åbne den udgivne import igen | Kan ikke lade sig gøre (K1), og den kan ikke længere fortrydes. **Fravalgt** |
| Skrive alt med redaktørens funktioner fra en planfil, som ved godsoprydningen (#471) | **Billigst, hvis det kun gjaldt 7b:** ingen databaseændring, og dublet-tjek og fortryd findes. Men bogens fakta bliver mærket som redaktionens og kan slettes som egne (K10, K11), forslagene forbliver ubrugte uden spor, fakta mister henvisningen til bogposten, og rettelserne ligger i flere hundrede sæt uden samlet fortrydelse. Specens anti-mål forbyder skrivning uden om importens skrivere. **Fravalgt som hovedvej**, brugt til 7 enkelttilfælde (5.4) |
| **Ny import med egen nøgle, importarten `tillaeg`** | Anbefalet. Kræver databaseændringer |

Det skal siges ligeud: 7b's få hundrede forslag kan ikke alene begrunde nye skrivere. Det gør de næste to bøger, 95 og 1.380 poster, og præsenslisterne, som skal bruge
det meste af det samme. 7b er det sikreste første brug: få personer, ingen levende, ingen nye personer og ingen ny bogtekst.

**To importer, ikke én:** `<grundlag>-fakta` (L2) og `<grundlag>-forhold` (L3), begge på samme kilde. Hver har sin egen frist og fortrydelse. Den udgivne import er deres **navngivne grundlag**
og står i tillæggets profil; forslag fra andre importer afvises.

### 5.2 To måder at bruge de samme skrivere på

Kernen er den samme. Kun spørgsmålet »må jeg skrive på denne person?« er forskelligt:

| Måde | Hvornår | Kontrol | Synlighed |
|---|---|---|---|
| **Almindelig import** | Slægten er ikke skrevet færdig endnu | Personen er importens egen (`kraev_egen_person`, som i dag) | Skjult til udgivelsen; fortrydes med slægten |
| **Tillæg** | Personen er allerede offentlig (7b nu, listerne senere) | `kendt_person` (T2): findes, ikke kladde, gruppens kanoniske række, bundet af en accepteret identitet fra grundlagsimporten og med i det godkendte ark. For L2 og L3 desuden `levende=false` | Synlig straks |

Bardenfleth og Ahlefeldt kan altså få fakta, godser og embeder **skjult, sammen med slægten**, hvis skriverne er klar, før deres import når `skrevet`. Ellers bruger de
tillægget efter udgivelsen, og først når deres egen frist på 14 dage er udløbet, for et tillæg på deres personer lukker den.

### 5.3 Fra forslag til skrivning

1. **Udvælg** (læsende): alle gældende forslag fra grundlagsimporten i leverancens kategorier, med person, bogpost, side og det, databasen har.
2. **Del op.** Et gods- eller embedsforslag er ofte en hel sætning. Rolle, periode og navn udpeges som **udsnit med tegnpositioner i forslagets egen tekst**; serveren klipper teksten ud selv, som
   ægtefællens navn i dag (`spouse_name`, `name_from`/`name_to`). Så kan et ord, bogen ikke har, aldrig blive skrevet. Udpegningen laves af faste regler (`tools/godser-471/forslag.py` kan
   genbruges til godser) og ellers af Claude lokalt.
3. **Slå op** (L3 og steder): afsnit 8.
4. **Sammenlign** med databasen: afsnit 6.
5. **Ark.** Projektejeren godkender listen samlet og svarer på tvivlskortene. Svarene bindes til arkets sha256.
6. **Forbered** i prod: importens række, afgørelser og accepterede fortolkninger. Det er private rækker; læseren ser ingen ændring.
7. **Udgiv** i én transaktion (T7): nye godser og organisationer, alle fakta eller relationer, `red_import_skrevet` og aktivering. Fejler ét led, skrives intet.

**Dækning (K12):** tillægget får sin egen kontrol. Hvert forslag i leverancens kategorier under grundlagsimporten skal enten være skrevet eller have en grund fra en lukket liste: `findes_i_forvejen`,
`samme_som_andet_forslag`, `bliver_i_biografien`, `ingen_person`, `om_en_anden`, `indtastet_i_redaktionen`, `ikke_et_gods`, `afvist`. Ét hul stopper udgivelsen. Det er samtidig
færdigkravet fra 1/12-designet.

### 5.4 Syv enkelttilfælde uden om skriverne

Adling (3) og adelsnavn (4) har en værdi og et subjekt, som ingen anden kategori deler. En ny regeltype til syv rækker koster mere end den giver. De skrives med `red_upsert_fakta` og bogens ord som kilde
i ét fortrydeligt sæt pr. række, efter udgivelsen af L2 og efter projektejerens ja, og forslagene får grunden `indtastet_i_redaktionen`. Det afviger fra 1/12-designets S7, hvor adelsnavn promoveres, og skrives i `docs/decisions.md`.
Viser Ahlefeldt mange adlinger, tages reglen op dér.

## 6. Ingen dubletter mod redaktøren

### 6.1 Reglen

Redaktørens egne rettelser vinder altid. Tillægget ændrer aldrig en eksisterende række og vælger aldrig om på en konklusion. Der sammenlignes med **alt**, personen og alle dens `samme_som`-poster har,
uanset hvem der skrev det:

| Databasen har | Tillægget gør |
|---|---|
| Intet af typen | Skriver faktum, bogens påstand, kilde og konklusion |
| Samme oplysning, også fra redaktøren | Skriver ingen dublet. Er det bogens egen oplysning fra samme udgave, er grunden `findes_i_forvejen`. Er den fra en anden kilde, lægges bogens påstand på samme faktum uden at røre konklusionen (T3, »bekræftet«) |
| En anden værdi af samme slags | Kort |
| Flere fakta, der kunne passe | Kort. Der vælges aldrig med `person_visnings_fakt` (T3) |
| Samme person og gods eller organisation, men anden rolle eller periode | Kort, medmindre bogen tydeligt nævner to perioder |

**Mod samtidige rettelser:** arket bærer en kontrolsum af det, databasen havde for personen. Den beregnes igen under skrivningens låse. Er den ændret, stopper hele udgivelsen, og kun de berørte personer
sammenlignes igen. Relationer tager samme lås pr. person og mål som `red_tilfoej_ejerforhold` og `red_tilfoej_embede`.

### 6.2 Det konkrete eksempel

Importen sprang op til 6 fødsels- og dødsforslag over. Redaktøren har siden skrevet tre datoer (VI-39's død, VI-32's død og S404-8's fødsel, §116). Forslagene bag dem
er formentlig **accepteret, men aldrig skrevet**: accepten tog alle navne, fødsler og dødsfald (206, `udvaelg_accept.sql`), og først skrivningen sprang dem over.
Et tillæg, der kun så på importens egne rækker, ville skrive dem en gang til. Med reglen ovenfor får de `findes_i_forvejen`. **De tre er den faste prøve på kopien** (F3 tæller dem).

### 6.3 Steder på fødsel og død

Findes faktummet i forvejen, kan stedet ikke tilføjes af en import (K9). Det gøres med redaktørens »Skift sted« (#775) ud fra en liste på højst 6. Er faktummet nyt, skrives stedet med det samme.

En dato **med** sted kan ikke skrives rigtigt i dag: bindingen kræver, at hele teksten står i `date_raw` (K6), mens #883 kræver, at stedet aldrig gør. Dåb, begravelse og vielse rammes også.
Løsning: en ny bindingsform, hvor forslagets tekst står i `vaerdi_tekst`, og `date_raw` skal være et udsnit af den. Det aftales med #883, som har samme behov for fødested og dåbssogn.

### 6.4 Fortrydelse

- L2 og L3 fortrydes hver for sig ved at køre skjul og fortryd i samme transaktion (T6, T7). Skjul alene afvises for et tillæg, fordi det intet ville skjule.
- Kun tillæggets egne rækker slettes: fakta, påstande, citationer, konklusioner, relationer, bindinger og nye godser og organisationer. Personer, familier og bogens tekst røres ikke.
- Fristen er 14 dage fra udgivelsen. Den lukker for altid, hvis redaktøren **retter** en af tillæggets rækker, fx vælger en anden påstand. Rettelser andre steder på samme person lukker den **ikke**: når
  importen ingen personer har, ser vinduet kun på dens egne rækker (`import_vindue_vurder`, 37451; læst, skal prøves).
- **Lægger** redaktøren en ny række oven på tillæggets, fx en oplysning på et af dets fakta eller en anden ejer på et nyt gods, bliver fortrydelsen afvist (`INDGAAENDE_POLYMORF`, `import_fortryd_beregn`), men kun
  til den nye række er fjernet igen.
- Bygger L3 på noget fra L2, fortrydes L3 først. De planlagte kategorier gør det ikke.
- **Efter fristen** retter man i Redaktionen som ved alle andre oplysninger (`red_ret_embede`, `red_ret_ejerforhold`). Skriveren skal derfor give hver relation præcis én citation på den valgte påstand, som de to
  funktioner kræver.

## 7. Synlighed og gennemsyn

**Kan de skrives skjult?** Godser og embeder kan ikke: en relation på en offentlig person og et nyt gods kan ses, så snart rækken findes (K7, K8). Det samme gælder en ny påstand på et faktum, der allerede vises.

**Nye fakta kan teknisk set godt,** siden §115 kom i prod 26/12: skrives konklusionen som `tilbagetrukket`, ser kun redaktøren faktummet, og udgivelsen skifter den til `afklaret`. Det er fravalgt:

- Statussen betyder »redaktionen har trukket den tilbage«. 17 fakta i prod har den allerede af den grund, og ingen kunne se forskel.
- Redaktørens egne funktioner gør et sådant faktum gyldigt, når en påstand vælges, eller typen udfyldes igen (`schema.sql` 9949, 10068). En enkelt oplysning kunne altså blive offentlig før resten.
- L3 kan ikke bruge det, så der skulle bygges to forskellige udgivelser.

Vil projektejeren se L2 på den rigtige side, før andre kan, er det muligheden, og den kræver da en særskilt status. Et egentligt »skjult«-felt på fakta, påstande og relationer ville ramme hver læseregel og er også fravalgt.

Følgen for gennemsynet:

1. **Før prod:** ét lokalt, interaktivt ark. Pr. person: bogens ord og side, det, databasen har, det nye, og hvordan navn, titel og »nævnt«-år vises før og efter, da de kan skifte (`visning_*`).
2. **På kopien:** hele forløbet køres på en frisk lokal kopi, og resultatet hentes med de samme læsefunktioner, siden bruger, som gæst.
3. **I prod:** udgivelsen sker i én transaktion. Ingen ser en halv import.
4. **Bagefter:** projektejeren ser siden igennem i fristen på 14 dage. Er noget galt i det hele, fortrydes tillægget; er én oplysning forkert, rettes den.

**Risikoen er til at bære:** en fejl kan ses offentligt, til den opdages. Men personerne er alle døde, biografien viser allerede bogens ord, og intet andet på siden ændres.

## 8. Godser, organisationer og steder

Godsoprydningen (#471) skyldtes, at importen dengang oprettede en ny række for hvert nyt navn. Reglen er derfor: **et navn, systemet ikke kender, opretter aldrig noget af sig selv.**

| Trin | Regel |
|---|---|
| Navneform | Små bogstaver, uden parentes, »til« og årstal. Alle gemte former slås op, også dem med parentes. Et sted slås op på `place_navneform` med `opslag=true` |
| Særlige rækker | En række, der er lagt sammen (`sammenlagt_i`), følges til den overlevende. En række mærket `ikke_gods` bindes aldrig og giver grunden `ikke_et_gods` |
| Præcis ét hit | Bindes. Gods og majorat med samme navn er to hits og dermed et kort |
| Næsten ens navne | Vises altid ved siden af »nyt gods«, så en dublet kan ses, før den opstår |
| Intet hit, gods | Linje på listen »nye godser« med art og sted fra bogen. Listen godkendes samlet; projektejeren kan i stedet pege på et eksisterende gods eller sige »ikke et gods« |
| Intet hit, organisation | Findes en organisation med rollens navn, bindes den, som hos Reventlow (K15). Ellers en linje på listen »nye organisationer« |
| Intet hit, sted | Faktummet skrives **uden** kobling til et sted. Bogens ord vises stadig; kun kortet mangler. Ingen kort og ingen nye steder i første omgang |
| »s.st.« og lignende | Aldrig et sted (`private.er_relativ_ordlyd`). Skrives uden kobling |

- Ejerskab: rollen er `ejer`, medmindre bogen skriver pant, forpagtning, leje eller medeje; så er det et kort (tjeklisten i `ny-udgave-erfaringer.md`). Perioden er bogens tegn, læst af `private.laes_periode`; en omvendt periode er et kort.
  Erhvervelsesmåden sættes kun, når bogen siger den. »X med Y (periode)« giver begge perioden; »X og Y (periode)« er et kort.
- Embede: en enkelt dato er tiltrædelsen, »var« og »nævnt som« er floruit (#530). Et embede og dets udnævnelse i samme sætning bliver til én relation; den anden får `samme_som_andet_forslag`.
- Citatet er godsets eller embedets fulde ord i bogen, ikke hele sætningen, som kan nævne andre personer.
- **Forventning:** bilag C fandt for s. 370-384 6 godser, vi har, og omkring 15 nye. Revenfeld (s. 404-412) er ikke talt. F5 giver tallet.
- **Kontrol efter:** antal nye godser i databasen er præcis antallet på den godkendte liste, og ingen to godser har samme navneform og art.

Arket er i sig selv køen. En fast »redaktørkø« i Redaktionen, som 1/12-designet nævner, bygges ikke for et tocifret antal. Viser Ahlefeldt hundredvis af ukendte godser, tages den op dér.

## 9. Hvem afgør hvad

**Maskinelt:** alt med præcis ét hit og ingen modstrid, gentagelser inden for samme bogpost, det, der allerede findes, omtaler og kategorier, der bliver i biografien. Claude gennemgår de udpegede udsnit
mod bogens tekst og afgør det, der kan afgøres af teksten, med en skreven grund.

**Projektejeren, nu (tre valg):**

1. **Skal uddannelse, bopæl, civilt erhverv, rejser og navnevarianter (28) blive i biografien?** *Ja (anbefalet):* de kan læses som i dag, og det er samme linje som for Reventlow. *Nej:* de får egne linjer
   under Fakta, og Reventlow, som ikke har dem, ser ufuldstændig ud ved siden af. Præsenslistens stillinger (#883) er en særskilt sag og er ikke berørt.
2. **Skal militære grader og militærtjeneste (56) stå under »Embeder og hverv«?** *Ja (anbefalet):* en ritmester vises ens i alle fire slægter. *Nej:* de bliver titler, og så står samme grad to steder alt efter slægt.
3. **Venter vi på den fælles vej?** *Ja (anbefalet):* de kommer senere, men kan fortrydes samlet, har kilde til bogposten, og værktøjet bruges igen. *Nej:* de kan skrives med redaktørens funktioner uden databaseændring, men
   står som redaktionens egne ord, og arbejdet skal gøres om for næste bog.

**Projektejeren, nu: fem afvigelser fra det godkendte design fra 1/12.** Hver kan besvares med ja eller nej; anbefalingen er ja til alle.

| | 1/12-designet | Her | Hvad et nej betyder |
|---|---|---|---|
| A | Adling og adelsnavn (7) skrives af importen (S7) | De skrives med redaktørens funktioner (5.4) | En ekstra regeltype i databasen for 7 rækker. Til gengæld fortrydes de sammen med L2 |
| B | Ukendte godser går i en redaktørkø (S9 og godsbeslutningen, `docs/decisions.md`) | De står på en liste i arket (afsnit 8) | En ny flade i Redaktionen skal bygges først |
| C | Kategorier, bogen ikke har, prøves på opdigtede data (L2) | De bygges først, når en bog har dem (afsnit 4) | Mere kode og flere prøver nu, uden et rigtigt eksempel |
| D | Steder afgøres (S9), før fakta med sted skrives (S7b) | L2 kommer før L3. Et ukendt sted giver et faktum uden kobling, som kan tilføjes i Redaktionen (afsnit 8) | L2 må vente, til hvert sted er afgjort |
| E | De unummererede poster bliver kort i L2 (`docs/decisions.md`, 7b L1a 3-5/12) | De holdes uden for (afsnit 15) | L2's ark får også op til 8 kort om placering |

**Projektejeren, senere:** ét ark pr. leverance: godkendelse af listen, de nye godser samlet og kun de kort, som reglerne ovenfor kræver. Mål: højst 10 kort pr. leverance. Kommer der over 25, forbedres reglerne,
før arket vises. Desuden de særskilte ja'er til databaseændring og skrivning i prod.

## 10. Hvad der genbruges, og hvad der bygges

**Genbruges uændret:** forslag og identiteter fra den første import, importens skriveliste og fortryd, autorisation og manifest, `apply_reimport.R`'s prøvekørsel, datolæsningen, `laes_periode`, godsreglerne fra #471,
sammenligningen af forslag med databasen fra trin 6m (`faktaforslag_maal.sql`, `faktaforslag_rettelse.py`), arkformatet og afgørelsespakken, `importstart`-mønstret med facit fra kopien.

**Fælles med [#883's plan](../plans/2026-12-25-praesenslister-tillaeg.md), del B.** Der bygges én udgave. Den, der kommer først, leverer:

| #883-opgave | L2/L3 |
|---|---|
| B1 Sletning af bogtekst | Bruges ikke (ingen ny bogtekst, ingen levende) |
| B2 Udgivelse i ét stykke | **Leveres her**, i den lette form uden nye personer |
| B3 Importart og `kendt_person` | **Leveres her**: grundlagsimport og kendt, afdød person. Reglerne for levende og private bliver i #883 |
| B4 Forslag fra listen | Bruges ikke; forslagene findes |
| B5 `tillaeg_faktum` og vielser | **Leveres her** for L2's kategorier. »Ændret« og stilling bliver i #883 |
| B6 Fortrydelse | **Leveres her** for et tillæg uden egne personer |
| B7 Basis og ark fra databasen | Udvælgeren deles; arket er L2/L3's eget |
| B0, B8-B10 | Bruges ikke |

**Kun L2/L3 bygger:** regler for floruit, dåb, begravelse, dekoration og vielse; bindingsformen for dato med sted; accept af et forslag fra en tidligere import; relationsskriver til gods og embede med en ny
regeltype (`structural_relation`); opslag og opslagsafgørelser; dækningskontrol for tillæg.

**Databaseændringer: ja.** De kan ikke undgås, fordi reglernes CHECK (K4), skriverens lukkede lister (K2, K3), dispositionernes art-liste og aktiveringen ligger i databasen. Ingen nye tabeller er nødvendige; afgørelser går
i `creation_import_disposition` med nye arter. Kravet om mindst én egen S3-batch i godkendelsen (K11a) skal lempes for `tillaeg`: her peger godkendelsen på
grundlagsimporten og arkets sha i stedet. Nye `red_*`-funktioner skal på de tre lister (db-rls, db-verify, ACL-blokken). Ingen ny adgang for gæster.

**Bardenfleth og Ahlefeldt har ikke bygget noget af dette** (gennemgået 26/12: `origin/feat/klassisk-importvaerktoejer` PR #901, `origin/feat/import-dato-omkring` PR #896 og den lokale gren `feat/ahlefeldt-importvaerktoejer`).
Begge udtrækker godser og embeder og kontrollerer udtrækket, men skriver kun navn, fødsel og død. PR #901 og #896 ændrer til gengæld
flere af de samme funktioner, bl.a. import-godkendelsen, aktiveringen, dækningen og `fact_create_har_sted`.

## 11. Rækkefølge, leverancer og bevis

### 11.1 Anbefalet rækkefølge

1. **Nu:** forespørgslerne i afsnit 13 og de lokale værktøjer (PR 1). De rører ikke databasen og står ikke i vejen for nogen.
2. **Bardenfleths databaseændringer** (#901) og #896. Bardenfleths import følger sin egen plan.
3. **Fælles kerne til tillæg** og derefter **7b's L2**.
4. **7b's L3.**
5. **Bardenfleth og Ahlefeldt** bruger de samme skrivere: skjult, hvis deres import ikke er skrevet endnu, ellers som tillæg efter deres frist. #883 bygger videre på samme kerne.

**Hvorfor:** beslutningen fra 25/12 lægger allerede tillægget oven på Bardenfleths databaseændringer, fordi de rører de samme funktioner; to udkast ville støde sammen. 7b skal prøve skriverne først, fordi fejl er lettest at se
og rette på få døde personer, og ikke på Ahlefeldts omkring 2.000. Og roadmappet kræver, at de tre igangværende importer er færdige, før en ny stamtavle begynder, så L2 og L3 skal alligevel bygges.

**Fravalgt:** 7b's L2 og L3 *før* Bardenfleths databaseændringer. Det ville give læseren oplysningerne tidligere, men #901 skulle så skrives om og prøves igen. Trækker #901 længe ud, tages valget op igen.

### 11.2 PR'er

| PR | Indhold | Database |
|---|---|---|
| 1 | Læsende udvælger, sammenligning, opdeling i udsnit og ark, med opdigtede prøver. Tallene fra afsnit 13 skrives ind her | Nej |
| 2 | Kerne: importart, grundlagsimport, `kendt_person`, accept, dækning, udgivelse i ét stykke, fortrydelse | DDL |
| 3 | L2-skriver: titel, tilnavn, floruit, dåb, begravelse, dekoration, vielse, dato med sted | DDL |
| 4 | L2 i kæden og kopibevis. Derefter prod-kørsel med eget ja | Nej |
| 5 | L3: opslag, nye godser og organisationer, relationsskriver | DDL |
| 6 | L3 i kæden og kopibevis. Derefter prod-kørsel med eget ja | Nej |
| 7 | Historik, status, decisions og erfaringer | Nej |

PR 3 og 5 kan ikke deles af i en halv regel: hver faktatype har regel, skriver, dækning og fortrydelse med i samme PR. Databaseændringer i prod følger den normale vej: grøn CI, sikkerhedskopi, `kraev-frisk`, én ændring ad gangen.

### 11.3 Prøver på en frisk kopi

1. Forbered → gæstens læsninger er uændrede → udgiv → fortryd → id-frit fingeraftryk af databasen er som før → kør igen med samme resultat.
2. **Resten er urørt:** Reventlows personer, familier, fakta og relationer og de 137 personers eksisterende fakta har samme fingeraftryk før og efter udgivelsen.
3. De tre redaktørdatoer (6.2) giver ingen nye rækker. En rettelse, der laves mellem ark og udgivelse, stopper den.
4. Fejl midt i udgivelsen efterlader intet synligt.
5. En redaktørrettelse på samme person, men et andet faktum, lukker ikke fristen; en rettelse af tillæggets egen række gør. En ny ejer på et nyt gods spærrer for fortrydelsen, til den er fjernet.
6. **Den første import kan stadig skjules og udgives igen,** efter at de fælles funktioner er ændret.
7. Som gæst: hver ny oplysning ses med kilde, 0 levende, `public_person_facts` holder sig langt under gæsters grænse på 3 s. `get_advisors` efter DDL.
8. Opgradering fra prods nuværende tilstand, ikke kun en frisk base.
9. Syntetisk volumenprøve på Ahlefeldts størrelse (2.000 personer), før skriverne bruges dér.

### 11.4 Færdigbevis

- **L2:** 0 huller i dækningen; hvert forslag i L2's kategorier er skrevet eller har en grund; hver ny påstand er bundet til sit forslag og viser bog og side; rundturen er grøn på kopien; projektejeren har set siden.
- **L3:** det samme, og alle tvivlskort er besvaret, antallet af nye godser er lig den godkendte liste, og ingen nye dubletter.
- Færdig i prod er først efter gæstekontrol bagefter. Et spring i dækning, fx uden kopi, er ikke et bevis.

### 11.5 GDPR og bogtekst

- Ingen af de 137 er levende (§116), og skriveren **kræver** `levende=false` igen i skriveøjeblikket. En person, der ikke opfylder det, stopper kørslen.
- Citater er korte udsnit om personen selv. Et udsnit, der nævner en anden person, er et kort.
- Arket, opdelingen og bogteksten ligger i den gitignorerede arbejdsmappe. I repoet står kode, opdigtede prøver, antal og kontrolsummer. Fejltekster rummer kun koder og nøgler.
- Tekst fra 1929 og 1948 læses kun af Claude. Codex ser kode og opdigtede prøver, aldrig arket.
- Hovedspørgsmålet om levende personer hos Bardenfleth løses dér (D1-D3), ikke her.

## 12. Værdi, og hvad der erstattes

- **Læseren:** kan se titler, begravelser, vielsesdatoer, godser og embeder som oplysninger med bog og side. De nye slægter dukker op på godsernes sider og på kortet, hvor stedet er kendt, og en person uden livsdatoer får et »nævnt«-år.
- **Redaktøren:** hver oplysning kan rettes for sig i stedet for kun at stå i en biografi.
- **Erstatter:** at læse op til 350 oplysninger i biografierne og taste dem ind én ad gangen, og den godsoprydning, der fulgte efter Reventlow-importen (179 dubletter). For Ahlefeldt er håndindtastning ikke realistisk.
- **Slægtskabssøgningen ændres ikke.** Den bygger på familierne, som er på plads.

## 13. Forespørgsler til hovedsessionen

**Ikke kørt.** Kolonnenavne er kontrolleret mod `schema.sql`. De læser kun og giver kun antal og koder, aldrig navne eller bogtekst. Kør dem med `default_transaction_read_only=on`, og sæt dette led forrest i hver:

```sql
WITH imp AS (SELECT id, source_id FROM private.creation_import WHERE import_key = 'daa-2018-20-7b-l1a'),
w AS MATERIALIZED (SELECT x.tabel, x.pk->>'id' AS id FROM private.creation_import_write x JOIN imp ON imp.id = x.import_id WHERE x.op = 'INSERT'),
p AS MATERIALIZED (SELECT pe.id FROM public.person pe WHERE pe.id::text IN (SELECT id FROM w WHERE tabel = 'person')),
n AS MATERIALIZED (SELECT DISTINCT i.interpretation_key FROM private.interpretation i WHERE i.id::text IN (SELECT id FROM w WHERE tabel = 'private.interpretation')),
f AS MATERIALIZED (SELECT c.id, c.interpretation_key, c.predicate, c.status, c.confidence, c.source_persona_id, si.canonical_person_id AS person_id,
         coalesce(c.value->>'raw', c.value #>> '{}') AS raa
       FROM private.interpretation_current c JOIN n USING (interpretation_key)
       LEFT JOIN private.source_persona_identity si ON si.source_persona_id = c.source_persona_id AND si.decision_status = 'accepted')
```

**F1. Forslag pr. kategori, status og person** (erstatter tallene i afsnit 4):

```sql
SELECT predicate, status, CASE WHEN source_persona_id IS NULL THEN 'uden persona' WHEN person_id IS NULL THEN 'persona uden person'
         WHEN person_id IN (SELECT id FROM p) THEN 'importens person' ELSE 'anden person' END AS hvem,
       count(*) AS forslag, count(DISTINCT person_id) AS personer, count(*) FILTER (WHERE confidence < 0.8) AS usikre
  FROM f GROUP BY 1, 2, 3 ORDER BY 1, 2, 3;
```

**F2. Hvad de 137 har nu, fra importen og fra redaktøren:**

```sql
SELECT 'fakta' AS art, fa.faktatype AS slags, fa.id::text IN (SELECT id FROM w WHERE tabel = 'fact') AS fra_importen, count(*) AS antal, count(fa.sted_id) AS med_sted
  FROM public.fact fa JOIN p ON p.id = fa.subjekt_id WHERE fa.subjekt_type = 'person' GROUP BY 1, 2, 3
UNION ALL
SELECT 'relation', r.objekt_type || ':' || r.rolle, r.id::text IN (SELECT id FROM w WHERE tabel = 'relation'), count(*), 0
  FROM public.relation r JOIN p ON p.id = r.subjekt_id WHERE r.subjekt_type = 'person' AND r.objekt_type <> 'organisation' GROUP BY 1, 2, 3
UNION ALL
SELECT 'embede', 'organisation', r.id::text IN (SELECT id FROM w WHERE tabel = 'relation'), count(*), 0
  FROM public.relation r JOIN p ON p.id = r.subjekt_id WHERE r.subjekt_type = 'person' AND r.objekt_type = 'organisation' GROUP BY 1, 2, 3
ORDER BY 1, 2, 3;
```

**F3. Fødsler og dødsfald, importen sprang over, og om redaktøren har skrevet dem** (forslag uden binding til en påstand, uanset status):

```sql
SELECT f.predicate, f.status, f.raa ~ '[,;]|[[:alpha:]]{5,}' AS maaske_med_sted, count(*) AS forslag,
       count(*) FILTER (WHERE f.person_id IN (SELECT id FROM p)) AS paa_importens_person,
       count(*) FILTER (WHERE f.person_id IN (SELECT id FROM p) AND EXISTS (SELECT 1 FROM public.fact fa WHERE fa.subjekt_type = 'person' AND fa.subjekt_id = f.person_id
         AND fa.faktatype = CASE f.predicate WHEN 'person.birth' THEN 'fødsel' ELSE 'død' END)) AS findes_i_forvejen
  FROM f WHERE f.predicate IN ('person.birth', 'person.death')
   AND NOT EXISTS (SELECT 1 FROM private.interpretation_promotion ip JOIN private.interpretation io ON io.id = ip.interpretation_id
                    WHERE io.interpretation_key = f.interpretation_key AND ip.target_type = 'assertion')
 GROUP BY 1, 2, 3 ORDER BY 1, 2, 3;
```

**F4. Vielser: kan forslaget knyttes til netop én familie?**

```sql
, v AS (SELECT person_id, count(*) AS forslag, count(*) FILTER (WHERE raa ~ '[0-9]{4}') AS med_aar
          FROM f WHERE predicate = 'event.marriage' GROUP BY 1),
fam AS (SELECT m.person_id, count(DISTINCT m.family_id) AS familier,
               count(DISTINCT m.family_id) FILTER (WHERE EXISTS (SELECT 1 FROM public.fact fa WHERE fa.subjekt_type = 'family' AND fa.subjekt_id = m.family_id AND fa.faktatype = 'vielse')) AS har_vielse
          FROM public.family_member m WHERE m.rolle = 'partner'
           AND (SELECT count(*) FROM public.family_member x WHERE x.family_id = m.family_id AND x.rolle = 'partner') = 2 GROUP BY 1)
SELECT CASE WHEN v.person_id IS NULL THEN 'uden person' WHEN fam.familier IS NULL THEN 'ingen familie med to partnere'
            WHEN v.forslag = 1 AND fam.familier = 1 THEN 'en til en' WHEN v.forslag = fam.familier THEN 'samme antal' ELSE 'forskelligt antal' END AS udfald,
       count(*) AS personer, sum(v.forslag) AS forslag, sum(v.med_aar) AS med_aar, sum(fam.har_vielse) AS har_allerede_vielse
  FROM v LEFT JOIN fam USING (person_id) GROUP BY 1 ORDER BY 1;
```

**F5. Godser: hvor mange kendte godser nævner hvert forslag?** 0 hit er et muligt nyt gods, 2+ et muligt kort.

```sql
, e AS MATERIALIZED (SELECT id, ' ' || btrim(regexp_replace(lower(regexp_replace(navn, '\(.*?\)', '', 'g')), '[^[:alnum:]]+', ' ', 'g')) || ' ' AS k
          FROM public.estate x WHERE x.slags IS DISTINCT FROM 'ikke_gods' AND x.navn IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'estate' AND r.subjekt_id = x.id AND r.rolle = 'sammenlagt_i')),
g AS MATERIALIZED (SELECT id, predicate, ' ' || btrim(regexp_replace(lower(raa), '[^[:alnum:]]+', ' ', 'g')) || ' ' AS k
          FROM f WHERE predicate IN ('person.estate', 'event.acquisition', 'mention.estate')),
t AS (SELECT g.id, g.predicate, g.k, (SELECT count(*) FROM e WHERE length(e.k) > 5 AND position(e.k IN g.k) > 0) AS hit FROM g)
SELECT predicate, least(hit, 2) AS hit_0_1_eller_flere, count(*) AS forslag, count(DISTINCT k) AS forskellige_tekster FROM t GROUP BY 1, 2 ORDER BY 1, 2;
```

**F6. Steder, samme spørgsmål:** samme form som F5:

```sql
, e AS MATERIALIZED (SELECT DISTINCT q.id, ' ' || btrim(regexp_replace(lower(regexp_replace(q.navn, '\(.*?\)', '', 'g')), '[^[:alnum:]]+', ' ', 'g')) || ' ' AS k
          FROM (SELECT id, navn FROM public.place WHERE type IS DISTINCT FROM 'relativ_henvisning'
                UNION ALL SELECT place_id, navneform FROM public.place_navneform WHERE opslag) q WHERE q.navn IS NOT NULL),
g AS MATERIALIZED (SELECT id, predicate, ' ' || btrim(regexp_replace(lower(raa), '[^[:alnum:]]+', ' ', 'g')) || ' ' AS k
          FROM f WHERE predicate IN ('person.burial', 'person.baptism', 'event.marriage', 'person.birth', 'person.death')),
t AS (SELECT g.id, g.predicate, g.k, (SELECT count(DISTINCT e.id) FROM e WHERE length(e.k) > 5 AND position(e.k IN g.k) > 0) AS hit FROM g)
SELECT predicate, least(hit, 2) AS hit_0_1_eller_flere, count(*) AS forslag, count(DISTINCT k) AS forskellige_tekster FROM t GROUP BY 1, 2 ORDER BY 1, 2;
```

**F7. Organisationer: antal, navne, der går igen, og hvor mange der blot er navngivet efter en rolle:**

```sql
, o AS (SELECT id, btrim(regexp_replace(lower(navn), '[^[:alnum:]]+', ' ', 'g')) AS k FROM public.organisation)
SELECT count(*) AS organisationer, count(DISTINCT k) AS forskellige_navne,
       count(*) FILTER (WHERE EXISTS (SELECT 1 FROM public.relation r WHERE r.subjekt_type = 'person' AND r.objekt_type = 'organisation' AND r.objekt_id = o.id
         AND btrim(regexp_replace(lower(r.rolle), '[^[:alnum:]]+', ' ', 'g')) = o.k)) AS navngivet_efter_rolle
  FROM o;
```

**F8. Embedsforslag, der hviler på samme sætning** (A2):

```sql
, em AS (SELECT io.observation_id, count(DISTINCT f.id) AS n, count(DISTINCT f.predicate) AS slags FROM f
           JOIN private.interpretation_observation io ON io.interpretation_id = f.id AND io.evidence_role = 'supporting'
          WHERE f.predicate IN ('person.office', 'person.court_office', 'person.rank', 'person.military_service', 'event.appointment', 'event.dismissal') GROUP BY 1)
SELECT least(n, 5) AS forslag_i_saetningen_5_er_flere, slags AS forskellige_slags, count(*) AS saetninger, sum(n) AS forslag FROM em GROUP BY 1, 2 ORDER BY 1, 2;
```

**F9. Importens tilstand** (bekræfter, at fristen er lukket, og at ingen anden import er i gang):

```sql
SELECT import_key, status, vindue_lukket_at IS NOT NULL AS frist_lukket FROM private.creation_import ORDER BY created_at;
```

**F10. Importens bogposter med og uden person og plads** (de unummererede, afsnit 15; samme led som `private.import_daekning`):

```sql
SELECT q.har_plads, q.har_person, count(*) AS poster
  FROM (SELECT sr.id,
               EXISTS (SELECT 1 FROM private.source_record_placement rp WHERE rp.source_record_id = sr.id) AS har_plads,
               EXISTS (SELECT 1 FROM private.source_record_anchor_current ac
                         JOIN private.source_observation o ON o.occurrence_id = ac.occurrence_id
                         JOIN private.source_mention m ON m.observation_id = o.id
                         JOIN private.source_persona_mention pm ON pm.mention_id = m.id AND pm.mention_role = 'primary'
                         JOIN private.source_persona_identity si ON si.source_persona_id = pm.persona_id AND si.decision_status = 'accepted'
                        WHERE ac.source_record_id = sr.id AND ac.decision_status = 'accepted') AS har_person
          FROM private.source_record sr WHERE sr.id::text IN (SELECT id FROM w WHERE tabel = 'private.source_record')) q
 GROUP BY 1, 2 ORDER BY 1, 2;
```

De tre indledningstekster (`slaegt_tekst`) tæller med uden plads og person.

F9 køres alene uden det fælles led. Er fristen ikke registreret lukket, er det ikke en fejl: den kan blive vurderet første gang, nogen forsøger at fortryde. F5 og F6 er grove: et kort navn kan ramme et almindeligt ord.
Et sammenlagt gods' gamle navn tælles ikke, så »0 hit« i F5 er lidt for højt. De bruges til at skønne antallet af kort, ikke til at binde. `maaske_med_sted` i F3 er et groft skøn; den rigtige prøve er `private.fact_create_har_sted`,
som en læserolle ikke kan kalde. Alle forespørgslerne kræver en rolle, der kan læse skemaet `private`.

## 14. Risici

| Risiko | Værn |
|---|---|
| En fejl ses offentligt straks | Ark og kopi før prod, udgivelse i ét stykke, fortrydelse af hele leverancen i 14 dage |
| Ændringer i fælles funktioner ødelægger den første imports skjul og genudgivelse, eller Bardenfleths vej | Prøve 6; bygges oven på #901; `check_import_regel` og aktivering får kun en ny gren for `tillaeg`. Genudgivelse af den første import kræver i forvejen commit `db738978c` |
| Forkert tolket embede: en hel sætning læst som ét embede, eller en andens embede | Kun udsnit af bogens tekst; kort ved en anden person; Claude kontrollerer hvert udsnit mod sætningen |
| Et gods oprettes to gange | Intet oprettes uden den godkendte liste; næsten ens navne vises altid; efterkontrol |
| Et nyt gods får andre ejere i fristen | Fortrydelse afvises, til de er fjernet igen (6.4). Der slettes aldrig noget, andre peger på |
| Udgivelse i én transaktion er for langsom for Ahlefeldt. En lokal prøve af 2.950 elementer tog 54 minutter, og årsagen er ukendt | Ikke et problem for 7b's størrelse. Prøve 9 skal bestås, før Ahlefeldt bruger skriverne; årsagen skal findes først |
| #883 og dette bygger det samme to gange | Tabellen i afsnit 10. Den session, der begynder, siger det i #883 |
| Rækkefølgen afhænger af #901 | PR 1 kan laves imens. Trækker #901 ud, tages valget i 11.1 op igen |

## 15. Uden for dette design

L4 (indledning, henvisninger, noter), hændelser og billeder (S12), steder uden kobling, koordinater og alt om levende personer.

**De otte unummererede poster** (fem efter VI-43 og tre hos Revenfeld) skulle blive kort i L2 (afvigelse E). De handler om, hvor en person hører til, ikke om fakta. L1b-planen lod projektejeren vælge slægt for de fem på kort (R3) og
oprette dem uden plads i stamtavlen; om alle otte har en person i prod, er ikke læst nogen steder. F10 viser det. Har de en person, får de fakta som alle andre, og kun pladsen i stamtavlen mangler, som afgøres i Redaktionen. Mangler
nogen en person, skal de have deres egen beslutning, for et tillæg opretter ingen personer.

## 16. Forslag til `docs/decisions.md`, når afsnit 9 er besvaret

> L2 og L3 i trin 7b skrives som to importer af arten `tillaeg` oven på den udgivne import, bygget sammen med #883's kerne og efter Bardenfleths databaseændringer. Uddannelse, bopæl, civilt erhverv, rejser og navnevarianter
> bliver i biografien. Afvigelserne A-E i designets afsnit 9 er godkendt. Grader og militærtjeneste er embeder som hos Reventlow. Adling og adelsnavn skrives med redaktørens funktioner. En ukendt stedform giver et faktum uden stedkobling, og et ukendt gods oprettes kun fra en godkendt liste.
