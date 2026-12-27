# Trin 7b, L2 og L3: øvrige fakta, godser og embeder som tillæg til udgivne personer

Status: **designudkast 2026-12-26, rettet samme dag** efter projektejerens svar, en måling i prod (kun antal) og et review. Alle spørgsmål til projektejeren er besvaret. Intet er bygget; [planen for de lokale værktøjer](../plans/2026-12-26-7b-l2-l3-lokale-vaerktoejer.md) er skrevet. Hver databaseændring og hver skrivning i prod kræver projektejerens særskilte ja.

## 1. Kort fortalt

De tre nye slægter står på siden med navne, datoer, familier og biografier. Deres titler, begravelser, vielsesdatoer, godser og embeder kan kun læses i
biografien. Man kan ikke søge på dem, og de står ikke på kortet eller på godsets side.

**Anbefaling:** skriv dem som to små, selvstændige importer oven på de udgivne personer, først fakta (L2) og så godser og embeder (L3). Hver kan fortrydes for
sig i 14 dage. Den fælles kerne bygges af præsenslisternes spor (#883). 7b bygger kun det, der skriver fakta, vielser, godser og embeder.

**Omfang:** 324 forslag på de 137 personer, plus 7 enkelttilfælde. Færre bliver til oplysninger, for nogle siger det samme to gange, og ti vielser mangler en
kendt ægtefælle. Resten er brugt, er omtaler eller bliver i biografien.

**Afgjort 26/12:** uddannelse, bopæl, civilt erhverv og rejser bliver i biografien, militære grader kommer under »Embeder og hverv«, og vi venter på den fælles vej.
Du har også sagt ja til, at syv oplysninger skrives med Redaktionens funktioner, at nye godser godkendes på én liste, og at godser og embeder kan rettes, men ikke
fjernes, efter 14 dage. **Tilbage er dine særskilte ja'er,** når der skal ændres eller skrives noget i prod.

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
| K11a | Godkendelsen, som skriverne kræver, skal have mindst én S3-batch, og writeren kræver, at den er importens egen. Et tillæg til L2 eller L3 har ingen | `creation_import_godkendelse.s3_batch_ids`, 32949, 32967 |
| K12 | Dækningskontrollen tæller kun bogposter, importen selv har skrevet. Et tillæg uden egne poster får derfor 0 huller, uanset hvad det glemmer, og `red_import_skrevet` godkender det | `private.import_daekning`, 35030; 36449 |
| K12a | Aktiveringen låser `change_set` eksklusivt til sidst, **efter** at rækkerne er skrevet. En almindelig importbatch tager ikke fortryd/slet-låsen. Redaktørens faktafunktioner begynder deres ændringssæt før skrivningen, men låser ikke personen, når de retter et faktum, der findes | `import_overgang_laas`, 36546-36560; `begin_import_kerne`, 36291; `red_upsert_fakta`, 9927 |
| K12b | En regel for tekst kræver arten `property`, og `event.marriage` er en `event` med et objekt som værdi. Kræver reglen en persons identitet, skal faktummet stå på personen, ikke på familien | 1515-1521, 1281, 27183 |
| K12c | Bogens embeder kan ikke slettes eller flyttes i Redaktionen, kun rettes i rolle og periode. Bogens ejerforhold kan heller ikke slettes, men de kan flyttes til et andet gods. Fakta kan trækkes tilbage (`red_tilbagetraek_fakta`); det kan forhold ikke. Reglerne gælder også Reventlows | `red_slet_relation`, 10812; `red_ret_embede`, 9175; `red_flyt_estate_relation`, 8380 |
| K12d | Redaktørens funktioner for godser, ejerforhold og embeder tager fortryd/slet-låsen delt, låser så gods, relation eller organisation og åbner til sidst ændringssættet. Fakta-funktionerne åbner ændringssættet uden den lås | fx `red_saet_estate`, 8332-8359; `red_tilfoej_embede`, 9129-9148; den dokumenterede orden P1-P13, 36196-36225 |
| K13 | Nye godser og steder fra en import er låst for sammenlægning og rettelse, mens dens frist er åben (`PLACE_7B_LAAST`) | fx 4118, 8533 |
| K14 | Personsiden viser også faktatyper, den ikke kender, med typens navn som etiket og sidst på listen. Der skal ikke bygges visning for de typer, der foreslås her | `personFacts.ts` (`typeRank`), `faktaVisning.ts:19` |
| K15 | Reventlows militære grader og hofembeder er indlæst som embeder. Uden en institution i bogen er organisationen navngivet efter rollen. Civilt erhverv og uddannelse blev i biografien | `extract-prompt.md:90-92`, `load_daa.R:774, 949-952` |
| K16 | Et trin i kæden har tre dele: en læsende udvælger, et manifest med lukket payload og en skriver. Nye klasser føjes til i `build_import_manifest.py`; `run_import_chain.py` kører prøve, autorisation og skrivning; `importstart.py` sammenligner med facit fra kopien | `build_import_manifest.py:1820-1945`, `run_import_chain.py:1-95`, `importstart.py:1-90` |

**Fra dokumenter, ikke efterprøvet i databasen:** udgivelsen, tallene i prod og redaktørens rettelser (`docs/database-historik.md` §116) og forslagenes samlede antal (`docs/superpowers/plans/7b-l1b/maalekoersel.md`).

**Målt i prod 26/12** (kun antal, afsnit 13): forslagene på de 137, datoerne uden faktum, vielser mod familier, importens tilstand og bogposter uden plads.

**Antaget, skal måles eller prøves:**

- A1. (Bekræftet 26/12: forslagene pr. kategori er de samme i prod som på målekopien.)
- A2. En del embedsforslag siger det samme to gange, fx et embede og udnævnelsen til det. Hvor mange er ikke målt (F8).
- A3. Vinduet for et tillæg ser kun på tillæggets egne rækker. Det er læst i `import_vindue_vurder` og skal prøves (11.3).
- A4. Udgivelse i én transaktion er prøvet på SQL-niveau i #883, ikke gennem `apply_reimport.R` og ikke med godser.

## 4. Omfang

Bogen gav 1.470 forslag (målt 26/12; de 1.409, regnestykket her bygger på, mangler 61 om børn og ægteskaber, som alligevel er uden for L2 og L3): 206 er accepteret i L1b (navn, fødsel, død), og 195 af dem blev til fakta, 87 var grundlag for familierne (vielserne bruges igen til dato og sted), 495 er omtaler (bruges kun til at slå navne op), 294 hører til L4, og 327 er L2 og L3's.
De 327 er 276 nye fakta, godser og embeder, 7 enkelttilfælde, 26, der bliver i biografien, og 18 på andre personer. De 48 vielser i tabellen er talt med under de 87.

**Målt i prod 26/12, forslag på de 137 personer.** Det er forslag, ikke rækker: et embede og dets udnævnelse kan være samme oplysning (A2).

| Leverance | Kategori og antal | I alt | Databasen i dag |
|---|---|---:|---|
| **L2, fakta** | titel 29, tilnavn 3 | 32 | Regel findes; skriveren mangler (K2, K4) |
| | floruit 31, begravelse 8, dåb 4, dekoration 1 | 44 | Regel og CHECK mangler |
| **L2, vielser** | dato og sted på familien | 48 | Regel og skriver mangler (K12b) |
| **L3, godser** | ejerskab 49, erhvervelse 12 | 61 | Regel, opslag og skriver mangler |
| **L3, embeder** | udnævnelse 45, grad 34, embede 21, hofembede 17, militærtjeneste 17, afsked 5 | 139 | Som L3, godser |
| **Behandles i alt** (skrives eller får en grund) | | **324** | |
| Enkelttilfælde (5.4) | adling 3, adelsnavn 4 (på linjen, ikke på en person) | 7 | Skrives med redaktørens funktioner |
| Bliver i biografien | bopæl 7, uddannelse 6, civilt erhverv 5, rejse 4, navnevariant 4 | 26 | Får grunden `bliver_i_biografien`. Invariant 6 |

Tilnavn er et faktum og ikke en navnevariant: databasen har en regel for det, og siden viser det allerede.

**Forslag på andre personer (19)** hører til poster, der er koblet til en person, som fandtes før importen: udnævnelse 4, militærtjeneste 3, hofembede 2, grad 2, uddannelse 2 og ét hver af titel, dekoration, vielse, gods, embede og
afsked. De skrives **ikke**. Tillægget må kun skrive på personer, grundlagsimporten selv oprettede, for på de andre har en anden udgave og redaktøren allerede sagt noget. De får grunden `person_findes_i_forvejen` og står
som en liste i arket, så redaktøren kan sammenligne dem i hånden.

**Fødsler og dødsfald:** intet at skrive. To dødsforslag på de 137 er uden påstand, men begge personer har allerede en død i databasen (6.2). Fire andre ligger på personer uden for de 137.

**Vielser:** 48 forslag er på de 137, og ét er på en person uden for dem. Målingen fordeler alle 49, og det vides ikke, i hvilken gruppe det ene ligger: 37 personer har ét forslag og én familie med to partnere, og én af dem har allerede en vielse. Én person har to forslag og to familier; de parres på ægtefællens navn, ellers bliver de et kort.
**Ti personer har et forslag, men ingen familie med to partnere.** De skrives ikke: en vielse står på en familie, og et tillæg opretter hverken personer eller familier. Den må heller ikke lægges på en familie med kun én kendt
forælder, for det ville påstå, at netop den ægtefælle er den ukendte. De får grunden `ingen_familie_med_begge` og står i arket med det antal familier, personen har. Læseren har vielsen i biografien. Opretter redaktøren senere
ægtefællen, tilføjes vielsen samtidig i Redaktionen.
**En vielse uden dato og sted i bogens ord** giver intet nyt, for familien siger allerede, at de er gift; den får `ingen_dato_eller_sted`. **Nævner bogen et andet navn end partnerens, er det et kort.**

**Steder på fødsel og død** tilføjes ikke af importen: faktummet findes, og en import må ikke ændre det (K9). Redaktøren kan gøre det med »Skift sted«. F6 giver antallet.

**De otte unummererede poster** (fem efter VI-43 og tre hos Revenfeld) skulle efter 1/12-designet blive kort i L2. Målingen viser, at alle otte har en person i prod og kun mangler en plads i stamtavlen. De får derfor fakta,
godser og embeder som alle andre. Pladsen er ikke et faktum og afgøres i Redaktionen.

Bisættelse, skilsmisse, dødsårsag, klosterindgang og fødenavn har 0 forslag og bygges, når en bog har dem.

## 5. Løsning

### 5.1 Valg af vej

| Vej | Vurdering |
|---|---|
| Åbne den udgivne import igen | Kan ikke lade sig gøre (K1), og den kan ikke længere fortrydes. **Fravalgt** |
| Skrive alt med redaktørens funktioner fra en planfil, som ved godsoprydningen (#471) | **Billigst, hvis det kun gjaldt 7b, men fravalgt af projektejeren 26/12:** ingen databaseændring, og dublet-tjek og fortryd findes. Men bogens fakta bliver mærket som redaktionens og kan slettes som egne (K10, K11), forslagene forbliver ubrugte uden spor, fakta mister henvisningen til bogposten, og rettelserne ligger i flere hundrede sæt uden samlet fortrydelse. Specens anti-mål forbyder skrivning uden om importens skrivere. **Fravalgt som hovedvej**, brugt til 7 enkelttilfælde (5.4) |
| **Ny import med egen nøgle, importarten `tillaeg`** | Anbefalet. Kræver databaseændringer |

Det skal siges ligeud: 7b's få hundrede forslag kan ikke alene begrunde nye skrivere. Det gør de næste to bøger, 95 og 1.380 poster, og præsenslisterne, som skal bruge
det meste af det samme. 7b er det sikreste første brug: få personer, ingen levende, ingen nye personer og ingen ny bogtekst.

**To importer, ikke én:** `<grundlag>-fakta` (L2) og `<grundlag>-forhold` (L3), begge på samme kilde. Hver har sin egen frist og fortrydelse. Den udgivne import er deres **navngivne grundlag**
og står i tillæggets profil; forslag fra andre importer afvises.

### 5.2 Kun som tillæg

Skriverne laves kun til tillægget, ikke også til en almindelig import. To måder ville give to sæt kontroller og prøver i de samme funktioner, og 7b kan kun bruge den ene.

En person må skrives på, når den findes, ikke er kladde, er gruppens kanoniske række, er bundet af en accepteret identitet **og er oprettet af grundlagsimporten** (INSERT på dens skriveliste), har
`levende=false` og står i det godkendte ark. Ved en vielse gælder `levende=false` **begge** parter.

Følgen for Bardenfleth og Ahlefeldt: de udgiver først deres slægt og får fakta, godser og embeder bagefter, når deres egen frist på 14 dage er udløbet. Et tillæg på deres personer ville ellers lukke den.

### 5.3 Fra forslag til skrivning

1. **Udvælg** (læsende): alle gældende forslag fra grundlagsimporten i leverancens kategorier, med person, bogpost, side og det, databasen har.
2. **Del op.** Et gods- eller embedsforslag er ofte en hel sætning. Rolle, periode og navn udpeges som **udsnit med tegnpositioner i forslagets egen tekst**; serveren klipper teksten ud selv, som
   ægtefællens navn i dag (`spouse_name`, `name_from`/`name_to`). Så kan et ord, bogen ikke har, ikke blive skrevet stille. Eneste undtagelse er en læst værdi (`laest`), fx året bag »s.å.«: den vises i arket ved siden af bogens ord og skrives kun, når projektejeren har godkendt arket. Udpegningen laves af faste regler (`tools/godser-471/forslag.py` kan
   genbruges til godser) og ellers af Claude lokalt.
3. **Slå op** (L3 og steder): afsnit 8.
4. **Sammenlign** med databasen: afsnit 6.
5. **Ark.** Projektejeren godkender listen samlet og svarer på tvivlskortene. Svarene bindes til arkets sha256.
6. **Forbered** i prod: importens række, afgørelser og accepterede fortolkninger. Det er private rækker; læseren ser ingen ændring.
7. **Udgiv** i én transaktion (T7): nye godser og organisationer, alle fakta eller relationer, `red_import_skrevet` og aktivering. Fejler ét led, skrives intet.

**Dækning (K12):** tillægget får sin egen kontrol. Hvert forslag i leverancens kategorier under grundlagsimporten skal enten være skrevet eller have en grund fra en lukket liste: `findes_i_forvejen`,
`samme_som_andet_forslag`, `bliver_i_biografien`, `person_findes_i_forvejen`, `person_ukendt`, `ingen_familie_med_begge`, `ingen_dato_eller_sted`, `om_en_anden`, `intet_embede`, `indtastet_i_redaktionen`, `ikke_et_gods`, `afvist`. Kontrollen ligger i **databasen**, i `red_import_skrevet`,
og ikke kun i værktøjet; i dag ville den godkende et tomt tillæg. Ét hul stopper udgivelsen. Det er samtidig færdigkravet fra 1/12-designet.

**Varighed og afbrydelse** (foreslåede grænser)**:** mens udgivelsen kører, kan ingen redaktør gemme. Den tidsmåles på kopien og må højst tage 30 sekunder dér. I prod opgiver den efter 5 sekunder, hvis den ikke får låsene, og stopper efter 60 sekunder.
Ryger forbindelsen, ved man ikke, om den nåede at blive gemt. Værktøjet læser derfor altid importens status, før det prøver igen.

**Når kontrolsummen stopper udgivelsen** (en redaktør har rettet noget siden arket): intet er skrevet for læseren, og importen står som `delvist skrevet`. Den forberedte del er bundet til det gamle ark og kan ikke genbruges.
Vejen er fortryd (`import_reverse` må køre fra den status), genåbn (`red_genaabn_import`) og en ny kørsel med et nyt ark. Kun de berørte personer skal ses igen; de andre svar følger med, når grundlaget har samme kontrolsum.
De accepterede forslag hører til skelettet og bliver stående, så accepten skal kunne genbruge dem i en ny kørsel.

### 5.4 Syv enkelttilfælde uden om skriverne

Adling (3) og adelsnavn (4) har en værdi og et subjekt, som ingen anden kategori deler. En ny regeltype til syv rækker koster mere end den giver. De skrives med `red_opret_fakta` og bogen som kilde
i ét fortrydeligt sæt pr. række, efter udgivelsen af L2 og efter et særskilt ja til skrivningen i prod, og forslagene får grunden `indtastet_i_redaktionen`. Det afviger fra 1/12-designets S7, hvor adelsnavn promoveres, og skrives i `docs/decisions.md`.
Viser Ahlefeldt mange adlinger, tages reglen op dér. `red_upsert_fakta` bruges ikke: den skriver oven i et faktum af samme type, også et, der er trukket tilbage. Til gengæld slår `red_opret_fakta` ikke
dubletter op, så det gør scriptet først.

**Adelsnavnet ændrer det navn, læseren ser:** en person med adelig titel på linjen vises som fornavn, titel og linjens adelsnavn (`adelsnavn.ts`). To forskellige navne på samme linje slår reglen fra. Der er fire forslag og tre nye
linjer, så projektejeren ser i arket, hvilket navn hver linje får, og hvem det ændrer.

### 5.5 Claudes svar, værnene og hvad de kommende skrivere skal vide

De lokale værktøjer lægger Claudes svar (`udsnit.json`) oven på faste regler. Formaterne står i byggeplanen.

- **`maal`** er valget af et gods eller en organisation, der findes. Fandt opslaget flere, vælges blandt dem; ramte det ét, kan et andet ikke vælges. `valgt_maal` viser, at valget er Claudes.
- **`art`** bruges kun, når godset er nyt. Uden arten i teksten eller svaret er den ukendt; »gård« gættes aldrig.
- **`ejerform`** er rollen på et gods. Siger teksten pant, forlening, leje, forpagtning eller andel, skal svaret sige den.
- **`grund`** lukker en række uden at skrive. Den gælder kun rækker, hvis tekst kan læses, og ikke rækker, sorteringen selv har lukket.
- **Værnene** går forud for ethvert svar: ikke død eller privat, kladde eller alias, fakta og forhold, der ikke er afklaret, en anden værdi i databasen, og intet dobbelt forhold. De rækker afgør kun projektejeren. Et svar kan heller ikke løse reglernes kort ved at udelade en del. Planen viser et afvist svar som `afvist_af_vaern` med begrundelsen.

**En skriver skal vide:**

1. `plan.json` har ikke bogens tekst. Teksten hentes fra forslaget i databasen.
2. Positionerne i `dele` er regnet i den unormaliserede tekst, i Unicode-tegn, `[fra, til)`.
3. `laest` går forud: står et delnavn der, bruges den værdi og ikke noget klip af teksten.
4. En række med `delresultater` har tomme felter øverst. Alt, der skrives, står i delresultaterne.
5. `plan.json` siger i `grundlag`, hvilken import, hvilket udtræk og hvilke svar den bygger på (`import_key` og to sha256). En skriver skal tage et nyt udtræk og stoppe, hvis det afviger; forslagenes `version` står i udtrækket.
6. Et floruit eller en dato med `laest` skrives med den læste værdi alene. Forslagets egen tekst kan handle om en anden person og må ikke gemmes som datoens tekst.

7. **Bindingen laves til sidst, og én gang pr. leverance.** `faktatillaeg_binding.py` kræver et nyt udtræk og en ny plan på en frisk kopi, stopper ved enhver forskel fra det godkendte ark og skriver `p_maal` og hele tilstanden.
   Tag den efter den seneste databaseændring, for en ny kolonne giver en ny sum. Begge leverancer bindes, før L2 skrives. Når L2 er udgivet, fornyes L3's binding med `--efter-import`: summen uden L2's egne rækker skal være den samme som før.
   Rører en databaseændring imellem dem en af de elleve tabellers kolonner, kan L3 ikke fornyes, og det skal løses, før L2 udgives.

## 6. Ingen dubletter mod redaktøren

### 6.1 Reglen

Redaktørens egne rettelser vinder altid. Tillægget ændrer aldrig en eksisterende række og vælger aldrig om på en konklusion. Der sammenlignes med **alt**, personen og alle dens `samme_som`-poster har,
uanset hvem der skrev det:

| Databasen har | Tillægget gør |
|---|---|
| Intet af typen | Skriver faktum, bogens påstand, kilde og konklusion |
| Samme oplysning, også fra redaktøren | Skriver ingen dublet. Er det bogens egen oplysning fra samme udgave, er grunden `findes_i_forvejen`. Er den fra en anden kilde, lægges bogens påstand på samme faktum uden at røre konklusionen (T3, »bekræftet«) |
| **Et faktum, der er trukket tilbage, eller et uden konklusion** | Kort, også når værdien er den samme. Redaktøren kan have fjernet det med vilje, og en ny påstand må ikke bringe det tilbage |
| En anden værdi, og typen har kun én værdi | Kort |
| En anden værdi, og typen kan have flere | Nyt faktum ved siden af, vist i arket. Er den ene tekst en del af den anden, er det et kort |
| Flere fakta, der kunne passe | Kort. Der vælges aldrig med `person_visnings_fakt` (T3) |
| Samme person og gods eller organisation, men anden rolle eller periode | Kort, medmindre bogen tydeligt nævner to perioder |

**Én værdi pr. person:** fødsel, død, dåb, begravelse, floruit. **Én pr. familie:** vielse. **Flere:** titel, tilnavn, dekoration, ejerforhold, embede. I dag tillader `fact_create` kun ét faktum pr. type (34719). For typer med flere
værdier skal en genkørsel derfor kendes på forslagets nøgle og ikke på typen.

**Samme grad som både titel og embede:** bogens titel (L2) og hofembede eller grad (L3) kan være samme ord. L2 og L3 sorteres derfor samlet, før L2 skrives. Adelige titler bliver titler; militære grader, hofembeder og embeder bliver
embeder, og det andet forslag får `samme_som_andet_forslag`. Står graden allerede som titel hos personen, også skrevet af redaktøren, er det et kort.

**Mod samtidige rettelser:** arket bærer en kontrolsum af det, databasen havde for personens gruppe, familierne (vielser), de brugte godser og organisationer og deres forhold til personen. Udgivelsen skal tage alle låse **først** og
beregne summen **derefter** (krav 1 og 2 i afsnit 10). Gøres det omvendt, kan en rettelse smutte ind imellem.

### 6.2 Det konkrete eksempel

To dødsforslag på de 137 personer blev accepteret, men aldrig skrevet: accepten tog alle navne, fødsler og dødsfald, og først skrivningen sprang dem over. Begge personer har i dag en død i databasen,
sandsynligvis fordi redaktøren skrev tre datoer lige efter udgivelsen (§116). Et tillæg, der kun så på importens egne rækker, ville skrive dem en gang til. Med reglen ovenfor får de `findes_i_forvejen` eller bliver et kort.
**De to er den faste prøve på kopien.** Målingen fandt ingen fødselsforslag uden påstand.

### 6.3 Dato med sted

**Stedet står aldrig i datofeltet** (aftalt med #883). I dag kan en dato med sted ikke bindes, fordi hele forslagets tekst skal stå i `date_raw` (K6). Det rammer dåb, begravelse og vielse.

Løsningen kræver ingen ny bindingsform for dåb og begravelse: bogens ord står i `vaerdi_tekst`, og reglen sammenligner dem som tekst. Skriveren kræver selv, at `date_raw` er et udsnit af bogens ord uden stedet. Det eneste, der skal
ændres, er regeltabellens kontrol, som i dag forlanger, at reglen har samme værditype som prædikatet (`date_raw`). Siden viser ikke datoen to gange, når den allerede står i teksten (`personFacts.ts`).

**Vielsen kræver mere (K12b):** en regel, der må tage arten `event`, en sammenligning med objektets tekst og en binding til et faktum på familien, som kræver, at bogpostens person er partner i netop den familie. Slås kravet om
personens identitet bare fra, kan en vielse bindes til en forkert familie uden fejl.

**Steder, der tilføjes bagefter:** har faktummet intet sted, kan redaktøren sætte det med »Skift sted« (#775, `red_flyt_fakta_sted`), som også gemmer bogens skrivemåde (`fact_stedform`). Så længe
fristen er åben, afvises det for tillæggets egne fakta (`PLACE_7B_LAAST`). **Steder tilføjes derfor først, når de 14 dage er gået.** Kendes stedet, når tillægget skrives, skrives sted og skrivemåde med det samme. Skrivemåden kan ikke gemmes uden et sted; den står i bogens ord.

### 6.4 Fortrydelse

- L2 og L3 fortrydes hver for sig ved at køre skjul og fortryd i samme transaktion (T6, T7). Skjul alene afvises for et tillæg, fordi det intet ville skjule.
- Kun tillæggets egne offentlige rækker og bindinger slettes: fakta, påstande, citationer, konklusioner, relationer, bindinger og nye godser og organisationer. Personer, familier og bogens tekst røres ikke.
  Skelettet bliver stående: importens række, godkendelsen, afgørelserne og de accepterede forslag.
- Fristen er 14 dage fra udgivelsen. Den lukker for altid, hvis redaktøren **retter** en af tillæggets rækker, fx vælger en anden påstand. Rettelser andre steder på samme person lukker den **ikke**: når
  importen ingen personer har, ser vinduet kun på dens egne rækker (`import_vindue_vurder`, 37451; læst, skal prøves).
- **Lægger** redaktøren en ny række oven på tillæggets, fx en oplysning på et af dets fakta eller en anden ejer på et nyt gods, bliver fortrydelsen afvist (`INDGAAENDE_POLYMORF`, `import_fortryd_beregn`), men kun
  til den nye række er fjernet igen.
- **Slettes en person, som tillægget har skrevet på, er fortrydelsen lukket for altid.** Personens rækker er væk, og en række, der mangler, regnes for en fremmed ændring (`import_vindue_vurder`). Resten rettes da i Redaktionen.
- Bygger L3 på noget fra L2, fortrydes L3 først. De planlagte kategorier gør det ikke.
- **Efter fristen** (K12c): fakta kan rettes og trækkes tilbage. Embeder kan rettes i rolle og periode, og ejerforhold kan desuden flyttes til et andet gods. **Men et embede eller et ejerforhold fra bogen kan ikke fjernes, og et embede
  kan ikke flyttes til en anden organisation.** Det er samme regel som for Reventlow (punkt 3 i afsnit 9). Skriveren giver hver relation præcis én citation på den valgte påstand, for ellers kan den slet ikke rettes.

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
| Præcis ét hit | Bindes. Arket viser altid godsets sted og art. **Nævner bogen et andet sted eller en anden egn, er det et kort:** to godser kan hedde det samme, og databasen kender måske kun det ene. Gods og majorat med samme navn er to hits og dermed et kort |
| Næsten ens navne | Vises altid ved siden af »nyt gods«, så en dublet kan ses, før den opstår |
| Intet hit, gods | Linje på listen »nye godser« med art og sted fra bogen. Listen godkendes samlet; projektejeren kan i stedet pege på et eksisterende gods eller sige »ikke et gods« |
| Intet hit, organisation | **Nævner bogen institutionen,** er den en linje på listen »nye organisationer«. **Kun når bogen ikke nævner nogen,** bruges organisationen med rollens navn, som hos Reventlow (K15) |
| Intet hit, sted | Faktummet skrives **uden** kobling til et sted. Bogens ord vises stadig; kun prikken på landkortet mangler. Den kan tilføjes efter fristen (6.3). Ingen tvivlskort og ingen nye steder i første omgang |
| »s.st.« og lignende | Aldrig et sted (`private.er_relativ_ordlyd`). Skrives uden kobling |

- Ejerskab: rollen er `ejer`, medmindre bogen skriver pant, forpagtning, leje, medeje eller forlening; så er det et kort (tjeklisten i `ny-udgave-erfaringer.md`; forlening er ikke ejerskab). Perioden er bogens tegn, læst af `private.laes_periode`; en omvendt periode er et kort.
  Erhvervelsesmåden sættes kun, når bogen siger den. »X med Y (periode)« giver begge perioden; »X og Y (periode)« er et kort.
- Embede: en enkelt dato er tiltrædelsen, »var« og »nævnt som« er floruit (#530). Et embede og dets udnævnelse i samme sætning bliver til én relation; den anden får `samme_som_andet_forslag`.
- Citatet er godsets eller embedets fulde ord i bogen, ikke hele sætningen, som kan nævne andre personer.
- Er en grad eller et embede allerede titel hos personen, gælder reglen i 6.1.
- **Forventning:** bilag C fandt for s. 370-384 6 godser, vi har, og omkring 15 nye. Revenfeld (s. 404-412) er ikke talt. F5 giver tallet.
- **Kontrol efter:** antal nye godser i databasen er præcis antallet på den godkendte liste, og ingen to godser har samme navneform og art.

Arket er i sig selv køen. En fast »redaktørkø« i Redaktionen, som 1/12-designet nævner, bygges ikke for et tocifret antal. Viser Ahlefeldt hundredvis af ukendte godser, tages den op dér.

## 9. Hvem afgør hvad

**Maskinelt:** alt med præcis ét hit og ingen modstrid, gentagelser inden for samme bogpost, det, der allerede findes, omtaler og kategorier, der bliver i biografien. Claude gennemgår de udpegede udsnit
mod bogens tekst og afgør det, der kan afgøres af teksten, med en skreven grund.

**Projektejeren har afgjort (26/12):** uddannelse, bopæl, civilt erhverv, rejser og navnevarianter bliver i biografien. Militære grader og militærtjeneste står under »Embeder og hverv«. Vi venter på den fælles vej.

**Projektejeren sagde også ja til tre ting samme dag:**

1. **Syv oplysninger skrives med Redaktionens funktioner,** ikke af importen: tre adlinger og fire adelsnavne. De kan fortrydes én ad gangen og står som redaktionens oplysninger med bogen som kilde. Adelsnavnet bestemmer, hvordan navnet på
   en person med adelig titel vises, så ændringerne vises i arket først. *Fravalgt:* at lære importen to nye slags oplysninger for syv linjers skyld.
2. **Nye godser godkendes på én liste i arket,** før noget skrives, med de godser, der ligner, ved siden af. Intet gods oprettes uden den. *Fravalgt:* en fast side i Redaktionen. Den kan tages op, hvis Ahlefeldt giver flere hundrede.
3. **Godser og embeder fra bogen kan rettes, men ikke fjernes, når de 14 dage er gået,** som hos Reventlow i dag. Rolle og periode kan rettes, og et ejerforhold kan flyttes til et andet gods. Et embede på en forkert institution eller person
   kræver en særskilt rettelse. *Fravalgt:* at bygge »træk tilbage« for godser og embeder nu, og at mærke dem som redaktionens egne, for så forsvinder det, at bogen har sagt det.

**Tekniske afvigelser fra designet fra 1/12, afgjort:** kategorier uden forslag bygges først, når en bog har dem. L2 kommer før L3, og et ukendt sted giver et faktum uden kobling.

*Bogstaverne fra første udkast:* A er punkt 1, B er punkt 2, C (kategorier uden forslag) og D (L2 før L3, ukendt sted) er afgjort, og E (de unummererede poster) er afklaret af målingen (afsnit 4).

**Projektejeren, senere:** ét ark pr. leverance: godkendelse af listen, de nye godser samlet og kun de kort, som reglerne ovenfor kræver. Mål: højst 10 kort pr. leverance. Kommer der over 25, forbedres reglerne,
før arket vises. Desuden de særskilte ja'er til databaseændring og skrivning i prod.

## 10. Hvad der genbruges, og hvad der bygges

**Genbruges uændret:** forslag og identiteter fra den første import, importens skriveliste og fortryd, autorisation og manifest, `apply_reimport.R`'s prøvekørsel, datolæsningen, `laes_periode`, godsreglerne fra #471,
sammenligningen af forslag med databasen fra trin 6m (`faktaforslag_maal.sql`, `faktaforslag_rettelse.py`), arkformatet og afgørelsespakken, `importstart`-mønstret med facit fra kopien.

**Arbejdsdeling med [#883's plan](../plans/2026-12-25-praesenslister-tillaeg.md), del B (aftalt 26/12).** #883 ejer kernen. Den er ikke bygget; deres detaljerede plan kommer, når #901 er i main, og B1 er færdig.

| #883-opgave | Ejer | 7b's brug |
|---|---|---|
| B1 Sletning af bogtekst | #883 | Skriverne følger B1's regler (nedenfor) |
| B2 Udgivelse i ét stykke | #883 | Bruges |
| B3 Importart og `kendt_person` | #883 | Bruges med en grundlagsimport (krav 3) |
| B5 `tillaeg_faktum` og vielser | #883 | Sammenligningen og udfaldene i 6.1 bruges. 7b føjer sine faktatyper, `event.marriage`, godser og embeder til |
| B6 Fortrydelse | #883 | Bruges |
| B7 Basis og ark fra databasen | #883 | Arket er 7b's eget; formen genbruges |
| B0, B4, B8-B10 | #883 | Bruges ikke |

**7b's krav til kernen.** Nr. 1, 2 og 5 er nødvendige, for at 7b kan bruge den:

1. **Alle låse tages, før der sammenlignes, og i den dokumenterede orden** (P1, P1a, P1b, P2, P7, P11, P12), og til sidst godser og organisationer, som ordenen ikke har i dag. Nu låses `change_set` først ved aktiveringen, når rækkerne er
   skrevet (K12a), så en rettelse kan nå ind efter sammenligningen. **Rækkefølgen alene er ikke nok:** en redaktør, der retter et gods, holder godset og venter på `change_set`, mens udgivelsen holder `change_set` og venter på godset (K12d).
   Forslag: udgivelsen af et tillæg tager fortryd/slet-låsen (P1a) **eksklusivt fra begyndelsen**; så er de funktioner enten færdige eller ikke begyndt. En delt lås må ikke gøres eksklusiv undervejs. #883 afgør formen, og prøve 4 viser, om den holder.
2. **Kontrolsummen beregnes efter låsene** og dækker også familier, godser og organisationer.
3. **Grundlagsimporten er navngivet i profilen.** Den skal være udgivet, og dens frist skal være registreret lukket (`red_luk_import_vindue`). For 7b er den endnu ikke registreret; det er en lille skrivning i prod med eget ja.
4. **Et forslag fra grundlagsimporten kan accepteres,** og et, der allerede er accepteret i en tidligere kørsel, genbruges (K3).
5. **Reglen »et tillæg kan ikke begynde, hvis kilden ikke er mærket« (B1's regel til B3) må kun gælde tillæg med ny bogtekst.** DAA 2018-20 er ikke mærket som sletbar og skal ikke være det; ellers kan 7b slet ikke begynde.
6. **Dækningen håndhæves i databasen** med en egen gren for `tillaeg` (K12).
7. **Godkendelsen peger på grundlagets S3-batches.** Så er listen ikke tom, og tabellens CHECK bliver uændret; kun writerens krav om egne batches får en gren for `tillaeg` (K11a).
8. **Fristen ser kun på tillæggets egne rækker og personer** (11.3, prøve 5).
9. **`lock_timeout`, tidsgrænse og statuslæsning** før en genkørsel (5.3).

**7b bygger:** regler for floruit, dåb, begravelse, dekoration og vielse; skriveren for faktatyper med flere værdier og for dato med sted; relationsskriveren til gods og embede med en ny regeltype (`structural_relation`); opslag og
opslagsafgørelser.

**B1's regler for hver ny skriver:** ingen bogtekst i egne hændelser og kvitteringer. Payloaden bærer tegnpositioner og kontrolsummer, aldrig ordene. Hver ny kolonne med tekst eller JSON får en linje i `private.bogtekst_steder()`, og
skriveren føjes til B1's prøver (`tests/sql/fixtures/bogtekst.sql`). Afgørelserne ligger i `creation_import_disposition`, som allerede er med i registret.

**Databaseændringer: ja, for både kernen og 7b's skrivere.** De kan ikke undgås, fordi reglernes CHECK (K4), skrivernes lukkede lister (K2, K3) og afgørelsernes art-liste ligger i databasen. Ingen nye tabeller fra 7b. Nye `red_*`-funktioner
skal på de tre lister (db-rls, db-verify, ACL-blokken). Ingen ny adgang for gæster.

**Rør ikke #901's funktioner, før den er i main.** Den retter 21 eksisterende funktioner, bl.a. `check_import_regel`, `import_daekning`, `creation_import_capture`, `validate_interpretation_promotion_items`, godkendelsen og aktiveringen. #896
ændrer desuden `fact_create_har_sted`.

**Bardenfleth og Ahlefeldt har ikke bygget noget af dette** (gennemgået 26/12: `origin/feat/klassisk-importvaerktoejer`, `origin/feat/import-dato-omkring` og den lokale gren `feat/ahlefeldt-importvaerktoejer`). Begge udtrækker godser og
embeder og kontrollerer udtrækket, men skriver kun navn, fødsel og død.

## 11. Rækkefølge, leverancer og bevis

### 11.1 Anbefalet rækkefølge

1. **Nu:** de lokale værktøjer (PR 1). De rører ikke databasen og står ikke i vejen for nogen.
2. **Bardenfleths databaseændringer** (#901) og #896. Bardenfleths import følger sin egen plan.
3. **#883's kerne:** B1, B3, B5, B2 og B6.
4. **7b's L2** og derefter **7b's L3.**
5. **Bardenfleth og Ahlefeldt** bruger de samme skrivere som tillæg, når deres egen frist er udløbet.

**Hvorfor:** beslutningen fra 25/12 lægger allerede tillægget oven på Bardenfleths databaseændringer, fordi de rører de samme funktioner; to udkast ville støde sammen. 7b skal prøve skriverne først, fordi fejl er lettest at se
og rette på få døde personer, og ikke på Ahlefeldts omkring 2.000. Og roadmappet kræver, at de tre igangværende importer er færdige, før en ny stamtavle begynder, så L2 og L3 skal alligevel bygges.

**Fravalgt:** 7b's L2 og L3 *før* Bardenfleths databaseændringer. Det ville give læseren oplysningerne tidligere, men #901 skulle så skrives om og prøves igen. Trækker #901 eller kernen længe ud, tages valget op igen.

### 11.2 PR'er

| PR | Indhold | Database | Kan begynde |
|---|---|---|---|
| 1 | [Lokale værktøjer](../plans/2026-12-26-7b-l2-l3-lokale-vaerktoejer.md): læsende udtræk, sortering af L2 og L3 samlet, opdeling i udsnit, opslag, sammenligning og lokal dækningsliste, med opdigtede prøver. Giver antallet af kort | Nej | **Nu** |
| 1b | Bindingen af godkendelsen (`faktatillaeg_binding.py`): er arket stadig det samme på en frisk kopi, hvad rører det, og hvad er kontrolsummen. Arket selv er lavet lokalt og godkendt 26/12 (192 oplysninger, ingen kort) og ligger uden for repoet | Nej | Bygget 27/12 |
| 2 | L2-skriver: titel, tilnavn, floruit, dåb, begravelse, dekoration, vielse, dato med sted | DDL | Når kernen er i main |
| 3 | L2 i kæden og kopibevis. Derefter prod-kørsel med eget ja | Nej | Efter 2 |
| 4 | L3: opslag, nye godser og organisationer, relationsskriver | DDL | Efter 3 |
| 5 | L3 i kæden og kopibevis. Derefter prod-kørsel med eget ja | Nej | Efter 4 |
| 6 | Historik, status, decisions og erfaringer | Nej | Til sidst |

PR 2 og 4 kan ikke deles i halve regler: hver faktatype har regel, skriver, dækning og fortrydelse med i samme PR. Databaseændringer i prod følger den normale vej: grøn CI, sikkerhedskopi, `kraev-frisk`, én ændring ad gangen.

### 11.3 Prøver på en frisk kopi

1. Forbered → gæstens læsninger er uændrede → udgiv → fortryd → id-frit fingeraftryk af de **offentlige tabeller og bindingerne** er som før → kør igen med samme resultat. Skelettet er ikke med i fingeraftrykket, for det
   bliver stående med vilje (6.4); det kontrolleres for sig.
2. **Resten er urørt:** Reventlows personer, familier, fakta og relationer og de 137 personers eksisterende fakta har samme fingeraftryk før og efter udgivelsen.
3. De to dødsforslag (6.2) giver ingen nye rækker. Et faktum, der er trukket tilbage, og et uden konklusion giver hver et kort.
4. **To forbindelser samtidig:** en redaktør retter et faktum, en vielse og et gods lige før og under udgivelsen. Enten venter redaktøren, eller udgivelsen stopper. Ingen baglås, ingen tabt rettelse. Derefter fortryd og ny kørsel med nyt ark.
5. **Fristen:** en rettelse på samme person, men et andet faktum, lukker den ikke. En rettelse af tillæggets egen række gør. En ny ejer på et nyt gods spærrer, til den er fjernet. En slettet person lukker for altid.
6. **Den første import kan stadig skjules og udgives igen, mens tillæggets rækker findes,** med værktøjet fra commit `db738978c` og de ændrede funktioner. Prøves både med åbent og fortrudt tillæg.
7. Fejl midt i udgivelsen og en afbrudt forbindelse lige ved slutningen efterlader enten intet eller alt, og værktøjet melder rigtigt hvilket.
8. Et tillæg med et glemt forslag bliver afvist af databasen, også når værktøjet springes over. En vielse kan ikke bindes til en familie, personen ikke er partner i, eller når en af parterne ikke har `levende=false`.
9. Som gæst: hver ny oplysning ses med kilde, 0 levende, `public_person_facts` holder sig langt under gæsters grænse på 3 s. `get_advisors` efter DDL.
10. Opgradering fra prods nuværende tilstand, ikke kun en frisk base.

En volumenprøve på Ahlefeldts størrelse hører til Ahlefeldts eget spor, før skriverne bruges dér.

### 11.4 Færdigbevis

- **L2:** 0 huller i dækningen; hvert forslag i L2's kategorier er skrevet eller har en grund; hver ny påstand er bundet til sit forslag og viser bog og side; rundturen er grøn på kopien; projektejeren har set siden.
- **L3:** det samme, og alle tvivlskort er besvaret, antallet af nye godser er lig den godkendte liste, og ingen nye dubletter.
- Færdig i prod er først efter gæstekontrol bagefter. Et spring i dækning, fx uden kopi, er ikke et bevis.

### 11.5 GDPR og bogtekst

- Ingen af de 137 er levende (§116), og skriveren **kræver** `levende=false` igen i skriveøjeblikket, ved en vielse for begge ægtefæller. En person, der ikke opfylder det, stopper kørslen.
- Citater er korte udsnit om personen selv. Et udsnit, der nævner en anden person, er et kort.
- Udtrækket, opdelingen, planen og arket ligger i en privat mappe uden for repoet; værktøjet afviser en sti inde i et git-træ. I repoet står kode, opdigtede prøver, antal og kontrolsummer. Fejltekster rummer kun koder og nøgler.
- Tekst fra 1929 og 1948 læses kun af Claude. Codex ser kode og opdigtede prøver, aldrig arket.
- Hovedspørgsmålet om levende personer hos Bardenfleth løses dér (D1-D3), ikke her.

## 12. Værdi, og hvad der erstattes

- **Læseren:** kan se titler, begravelser, vielsesdatoer, godser og embeder som oplysninger med bog og side. De nye slægter dukker op på godsernes sider og på kortet, hvor stedet er kendt, og en person uden livsdatoer får et »nævnt«-år.
- **Redaktøren:** hver oplysning kan rettes for sig i stedet for kun at stå i en biografi.
- **Erstatter:** at læse op til 324 oplysninger i biografierne og taste dem ind én ad gangen, og den godsoprydning, der fulgte efter Reventlow-importen (179 dubletter). For Ahlefeldt er håndindtastning ikke realistisk.
- **Slægtskabssøgningen ændres ikke.** Den bygger på familierne, som er på plads.

## 13. Forespørgsler til hovedsessionen

**Kørt i prod 26/12, kun antal** (forespørgslerne står i denne fil i commit `dba397f51`):

| Nr. | Svar |
|---|---|
| F1 Forslag pr. kategori | Tabellen i afsnit 4. Målingens sum på 324 rummer adling 3 og ikke tilnavn 3; tabellens 324 er omvendt |
| F3 Datoer uden påstand | 2 dødsforslag på de 137, begge med et faktum i forvejen; 4 på andre personer |
| F4 Vielser og familier | 37 personer en til en (1 har allerede en vielse), 10 uden familie med to partnere, 1 med to forslag og to familier |
| F9 Importens tilstand | Udgivet; fristen er ikke registreret lukket (krav 3 i afsnit 10) |
| F10 Bogposter | 93 med plads og person, 8 uden plads, men alle med person, og 3 indledninger uden begge |

**Ikke kørt: F2 og F5-F8.** PR 1's værktøj giver bedre tal end F5-F8, for det slår op med de rigtige regler. De behøver derfor kun køres, hvis tallene skal bruges før. De læser kun og giver kun antal og koder, aldrig navne eller bogtekst. Kør dem med `default_transaction_read_only=on`, og sæt dette led forrest i hver:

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

F5 og F6 er grove: et kort navn kan ramme et almindeligt ord, og et sammenlagt gods' gamle navn tælles ikke, så »0 hit« i F5 er lidt for højt. De bruges til at skønne antallet af kort, ikke til at binde. Alle kræver en rolle, der kan
læse skemaet `private`. PR 1's udvælger giver de samme tal på en kopi.

## 14. Risici

| Risiko | Værn |
|---|---|
| En fejl ses offentligt straks | Ark og kopi før prod, udgivelse i ét stykke, fortrydelse af hele leverancen i 14 dage |
| Ændringer i fælles funktioner ødelægger den første imports skjul og genudgivelse, eller Bardenfleths vej | Prøve 6; bygges oven på #901. Genudgivelse af den første import kræver i forvejen commit `db738978c` |
| Forkert tolket embede: en hel sætning læst som ét embede, eller en andens embede | Kun udsnit af bogens tekst; kort ved en anden person; Claude kontrollerer hvert udsnit mod sætningen |
| Et gods oprettes to gange | Intet oprettes uden den godkendte liste; næsten ens navne vises altid; efterkontrol |
| En forkert oplysning opdages efter de 14 dage | Fakta kan trækkes tilbage. Godser og embeder kan kun rettes (afsnit 9, punkt 3) |
| En rettelse i Redaktionen smutter ind under udgivelsen, eller de to låser hinanden | Krav 1 og 2 i afsnit 10; prøve 4 |
| Et nyt gods får andre ejere i fristen | Fortrydelse afvises, til de er fjernet igen (6.4). Der slettes aldrig noget, andre peger på |
| Udgivelse i én transaktion tager for lang tid | 7b er lille; grænserne i 5.3. Ahlefeldts trin på 54 minutter skyldtes et opslag, der læste alle fortolkninger, og forkert statistik på en tom base. Opslaget er rettet i #901, og trinnet tog derefter 323 sekunder. Ahlefeldt prøver selv sin størrelse |
| #883's kerne passer ikke til 7b | Kravene i afsnit 10 gives til #883, før deres plan skrives. Krav 5 stopper ellers 7b helt |
| Rækkefølgen afhænger af #901 og kernen | PR 1 kan laves imens. Trækker de ud, tages valget i 11.1 op igen |

## 15. Uden for dette design

L4 (indledning, henvisninger, noter), hændelser og billeder (S12), steder uden kobling, koordinater og alt om levende personer.

## 16. Beslutninger

Beslutningerne står i [`docs/decisions.md`](../../decisions.md) under »L2 og L3 i 7b skrives som to tillæg til de udgivne personer (2026-12-26)«.
