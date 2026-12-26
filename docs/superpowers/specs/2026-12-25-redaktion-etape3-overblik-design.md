# Redaktionens etape 3: Overblik, fælles søgning og ny menu

**Status:** uafhængigt gennemgået to gange (begge: GO med rettelser, indarbejdet); godkendt af projektejeren 2026-12-25. Plan: [2026-12-25-redaktion-etape3-overblik.md](../plans/2026-12-25-redaktion-etape3-overblik.md). Udfylder afsnit 4, 5, 6.3 og 7 i det godkendte
[paraplydesign](2026-12-23-redaktion-samlet-interface-design.md). Issue #552. Optællingen er læst i koden på `main` (`bd3093018`).
Den rigtige database er ikke målt; de manglende tal står i afsnit 9.

**Tilføjet i planen:** endnu en læsefunktion, `red_sted_navneformer_alle`, fordi søgningen ellers ikke kan finde steder på deres navneformer (planens Task 5). Godkendt sammen med planen 2026-12-25.

## 1. Kort fortalt

Når du åbner redaktionen, ser du, hvad der venter på dig, og hvad der sidst blev ændret. Ét søgefelt finder personer, familier, godser,
steder, organisationer og kilder. De 15 menupunkter bliver til seks pladser. De skærme, hvor man retter, bliver, som de er. De får en ny ramme, og
listerne husker filter og søgning.

**Rammer det prod?** Én ny læsefunktion til »Seneste ændringer« (afsnit 6). Alt andet er kun hjemmesiden og én lille ændring i appen.
Ingen nye tabeller, ingen nye rettigheder til gæster, ingen ændring af data.

**Ikke med:** ret af organisationer, våben og kilder (etape 5), lister over uenige datoer og mulige dubletter (etape 6), søgning i bøgernes tekst
(#132), forslag fra medlemmer (#128), nyt overblik i appen (etape 7). Ingen gammel skærm lukkes.

## 2. Hvad menupunkterne kan i dag

Talt i `web/src/Redaktion.tsx` (`ENTITIES`) og de skærme, den viser. 16 nøgler, heraf 15 i menuen og én skjult (`narrative`).

| Punkt i dag | Hvad kan man? | Ny plads |
|---|---|---|
| **Personer** | Søg på navn, filter på linje, sortér på navn eller fødeår, hop til bogstav, opret. Den gamle skærm retter fakta, forældre, familie, embeder, godser, begivenheder, samme person i en anden udgave, levende og privat, tekster, minihistorier, billeder, historik og sletning. »Åbn samlet« fører til den nye side | Personer |
| – Kvalitetsark | Læsefejl: seks statusfiltre samt filtre på kilde, linje, felt, reviewstatus og publicering; kolonner; ret, godkend, udskyd; historik | Personer, som visning |
| **Familier** | Vielse og skilsmisse (vælg, ret, slet, tilføj), børn (tilføj, rækkefølge, sikkerhed, fjern), samme familie i andre udgaver, historik | Personer, som fane |
| **Slægten** | Indledning og én række pr. linje; biografi pr. udgave, ny udgave, billeder, historik | Mere |
| **Godser** | Opret, navn, art, majorat, ejere, billeder, læg sammen, historik | Godser |
| **Majorater** | Det samme, set fra majoratet, med gårde over tid. Et majorat er et gods med arten grevskab, baroni eller stamhus | Godser, som fane |
| **Steder** | Kortredaktøren: fire filtre, søg, kort, punkt og sikkerhed, nyt sted, navn, type, læg sammen, flyt oplysninger, navneformer, slet, historik | Steder |
| **Organisationer** | Kun en liste. »Kan endnu ikke rettes her« | Mere |
| **Våben** | Liste over beskrivelser; ejere, mærke, billeder, historik. Teksten kan ikke rettes | Mere |
| **Kilder** | Kun en liste med titel og art. Udgave og år vises ikke | Mere |
| **Medier** | Seks køer med antal, søg, oplysninger, rettigheder, tilknytning, portræt, flet, erstat, papirkurv, historik | Billeder |
| **Forældre-konflikter** | Liste over personer med flere mulige forældrepar, **også dem, der er afgjort**; link til personen | Overblik |
| **Kildepersonaer** | Filter på status, rolle og kilde, 50 ad gangen; afgør, hvem en person i kilden er | Overblik |
| **Sammenlign udgaver** | Kobl personer på tværs, publicér, fortryd beslutninger | Overblik |
| **Feed-styring** | Fastgjorte og skjulte kort på forsiden, publicerede historier | Mere |
| **Slettede personer** | Fortryd sletning, slet helt | Mere |
| – Ventende filsletninger | Står i sidebjælken, når der er nogen; prøv igen | Overblik og Slettede personer |
| Skjult: `narrative` | Kun via adressen | Adressen virker fortsat |

**Fundet undervejs, og rettes her:**

1. Tallet ved Forældre-konflikter tæller også afgjorte sager. Fejler opslaget, vises intet tal, og det ligner en tom liste (#860 R39-12).
2. Fejler hentningen af en liste, står der »Ingen liste-kilde endnu«, som om listen ikke fandtes.
3. Kun Personer/Kvalitetsark huskes. Søgning, sortering og filter glemmes ved hvert skift og står ikke i adressen.
4. Listen over forældre-konflikter hentes i ét kald og klippes ved 1.000 rækker uden besked (rest fra #860 R39-08).
5. Der er intet link fra redaktionen til hjemmesiden.

## 3. Rammen

```
Redaktionen   Overblik  Personer  Godser  Steder  Billeder  Mere ▾   [Søg]   Til Aarbogen ↗   Øvetilstand  navn · Log ud
```

- Punkterne er links, så de kan åbnes i en ny fane. Sidebjælken forsvinder, og skærmene får dens plads.
- **Personer** har to faner, *Personer* og *Familier*, og visningen *Kvalitetsark*. **Godser** har *Godser* og *Majorater*.
- **Øvetilstand** og båndet står fast øverst på alle sider. Skift af menupunkt, søgefeltet i toppen og tilbageknappen går gennem den nuværende advarsel om ugemt tekst.
- **Forklaringer** (slår hjælpeteksten på den gamle personskærm til og fra) flytter fra toplinjen til den skærm. Menupunkternes antal poster
  flytter til listernes overskrift.
- **Det faste »Reventlow ▾« fjernes.** Menuen gælder alle slægter (afsnit 8, #916).
- **Andre end redaktører** kan i dag åbne redaktionen i øvetilstand. De får den nye menu, men lander på Personer og får hverken antal,
  Overblik eller seneste ændringer. Der sendes ingen af de opslag for dem.
- **Telefonbredde** (højst 720 px): bunden har *Overblik*, *Søg* og *Mere*; Mere rummer alle punkter. Skærme uden telefonlayout siger »Bedst på computer«.

**Adresser.** Alle nuværende virker, og en adresse med id åbner den samme post som før. Nyt:

| Adresse | Viser |
|---|---|
| `/redaktion` | Overblik (i dag: den første person) |
| `/redaktion/soeg?q=…` | Søgning |
| `/redaktion/steder/<id>` | Kortredaktøren med stedet valgt |
| `/redaktion/<slags>` | Listen i fuld bredde (i dag: den første person er åbnet på forhånd) |
| `…?q=…&filter=…&sortering=…` | Listen med søgning, filter og sortering. Ukendte værdier ignoreres |
| `/redaktion/media?filter=…`, `/redaktion/kildepersonaer?filter=…`, `/redaktion/foraeldre-konflikter?filter=…` | Skærmen med den kø eller status valgt, så link fra Overblik rammer det rigtige |
| `/redaktion/steder?q=…` | Kortredaktøren med søgningen udfyldt |
| `/redaktion/person?visning=kvalitetsark` | Kvalitetsarket. Det gemte valg gælder kun `/redaktion/person` helt uden id og parametre, så »Vis alle« fra søgningen altid viser listen; **en adresse med id viser altid personen** |

Listens egen søgning, filter og sortering **udskifter** adressen og giver ikke et nyt trin i tilbageknappen, som derfor fører til den forrige side.
Selve udskiftningen går uden om rammens advarsel om ugemt tekst (`forbiVagt` i `web/src/router.ts`), fordi en post ved siden af listen bliver stående.
**Lukker filterskiftet en formular, gælder skærmens egen advarsel fortsat.** Det er tilfældet i Kildepersonaer, hvor et nyt filter lukker sagen og rydder begrundelsen.
Pladsen på listen huskes, så længe fanen er åben.

## 4. Lister

**Hvor står listen?** Uden valgt post fylder den hele bredden og viser alle kolonner i tabellen herunder. Åbnes en post i en gammel skærm, står listen
ved siden af som i dag, med navn og nøgleoplysning. Den samlede personside har fuld bredde som i dag. I telefonbredde vises enten liste eller post.

**Én fælles beskrivelse pr. slags post** (paraplyens afsnit 7), i almindelig kode under `web/src/redaktion/`: navn i ental og flertal, plads i
menuen, adresse, hvordan rækkerne hentes, hvad der søges i, hvilke filtre der findes, og om skærmen er bedst på computer. Menu, søgning og
lister læser derfra. Beskrivelsen har ikke felter til arbejdsbordet; de kommer i etape 4.

Alle rækker har samme opbygning. Overskriften er et link.

| Slags | Navn og nøgleoplysning | Hvor den står eller bruges | Mærker (også filter) |
|---|---|---|---|
| Person | Navn, leveår | Udgave, linje og nummer | Forældre ikke afgjort · Ikke publiceret · Levende · Privat |
| Familie | »A ⚭ B«, vielsesår | Udgave, antal børn | – |
| Gods, majorat | Navn, art | Majorat eller sted, antal ejere | Uden sted |
| Organisation | Navn, art | Antal personer | – |
| Kilde | Titel, udgave, år | – | – |
| Våben | Beskrivelsens begyndelse | Slægt eller linje | – |
| Slægt, linje | Navn | Udgave | – |

- Steder, Billeder, Kvalitetsark, Kildepersonaer, Sammenlign udgaver, Feed-styring og Slettede personer beholder deres egne lister.
  Det eneste nye i dem er, at Steder, Billeder og Kildepersonaer læser søgning eller filter fra adressen (afsnit 3).
- Forældre-konflikter får filteret *Mangler afgørelse* / *Alle*. Alle rækker hentes, også over 1.000.
- Personlistens linjefilter, sortering og bogstaver bevares, og det samme gør »+ Opret person« og »+ Opret gods« med det, der står i søgefeltet.
- **Fra en liste til en post:** øverst på posten står »2 af 7 · Forrige · Næste · Tilbage til listen«. Rækkefølgen er listens, som den så ud, da posten
  blev åbnet. Forrige og Næste går gennem advarslen om ugemt tekst og udskifter adressen, så tilbageknappen fører til listen. Åbnes en post direkte, vises linjen ikke.
- En liste siger altid, om den hentes, er tom, eller ikke kunne hentes; i sidste tilfælde med »Prøv igen«.

## 5. Søgning

- Feltet i toppen åbner `/redaktion/soeg`. Resultaterne er grupperet pr. slags, højst fem i hver, med »Vis alle«, som åbner listen med samme søgning.
- **Navn** findes med læsernes regler fra `@daa/core` (`soeg.ts`), så »Reventlov« også finder »Reventlow«. Steder findes også på deres navneformer,
  familier på begge partnere, kilder på titel og udgave.
- **Årstal** gælder personers fødsel og død, familiers vielse og kilders år. Godser, steder og organisationer har intet år; søges der kun på et
  årstal, står der, at de ikke er med.
- Søgningen sker i browseren på de samme rækker som listerne. Familier, godser, organisationer og steder hentes, første gang søgningen åbnes.
  Fejler én slags, siger dens gruppe det, og de andre vises.
- En person, der står i to udgaver, giver to rækker med hver sin udgave, som i listen i dag.
- Bogtekst (#132) kan senere være endnu en gruppe.

## 6. Overblik

To dele, der hentes hver for sig. Fejler en del, står det dér, med »Prøv igen«; resten vises. Hver del har sin egen fejlgrænse (#860 R39-11).

**A. Kræver din stilling.** Kun det, der kan tælles pålideligt i dag. Tallet er altid det samme som antallet på den liste, linket åbner.

| Linje | Hvad tælles | Databaseændring |
|---|---|---|
| Forældre, der ikke er afgjort | `red_foraeldre_konflikt`, hvor status er tom eller andet end `afklaret`, og hvor personen ikke er markeret »forældre ukendt« (dér afviser databasen et valg) | nej |
| Kildepersonaer | Forslag, uafklarede og uafklarede dubletter, hver sit tal. Køen giver højst 100 ad gangen, så over 99 vises »100 eller flere« | nej |
| Billeder uden rettigheder eller ikke offentliggjort | Køen »Rettigheder« under Billeder, samme regel | nej |
| Godser uden sted | Hverken sted eller godssted; med majorater, uden sammenlagte og »ikke et gods« | nej |
| Filer, der venter på sletning | `red_person_purge_udbakke`; vises kun, når der er nogen | nej |

Tal og liste beregnes af samme funktion i koden. For forældre hentes alle rækker og markeringerne »forældre ukendt«, og forskellen findes i browseren, fordi
databasens oversigt ikke kender markeringen. En tom status betyder »aldrig afgjort« og skal med.

Under linjerne står et link til *Sammenlign udgaver* uden tal. Et 0 vises som »Ingen lige nu«. Et tal, der ikke kunne hentes, vises som »Kunne ikke hentes«.
Uenige datoer er **ikke** med: de skal tælles med kernens regel, og der er endnu ingen skærm, hvor de kan afgøres (etape 6).

**B. Seneste ændringer.** De 20 nyeste handlinger og »Vis ældre«. Hver række har tidspunkt, hvem, hvad der skete, hvilken post (link) og »Fortryd« med
samme regler, spørgsmål og svar som i postens egen historik (`historikTekst`, `fortrydValg`, `useFortryd`). Posten nævnes altid, også når der kun er én.
Ét klik kan give mange ændringer i databasen, fx »Afvis alle kandidater«. De vises som én række, »12 ændringer i samme handling«, der kan foldes ud.
»Fortryd« står kun på en række med én ændring. Er der flere, folder man ud, og hver ændring har sin egen. Er nogle fortrudt, står der »3 af 12 fortrudt«.

### Hvilke ændringer vises?

Besluttet af projektejeren 25/12: **kun det, nogen har gemt med en knap på hjemmesiden eller i appen.** Databasen har siden etape 1 gemt et nummer for hver sådan
handling (`change_set.handling_noegle`). Importer og store rettelser fra Mac'en har intet nummer. De bruger ofte de *samme* funktioner som
knapperne, så funktionens navn kan ikke skille dem ad, og én rettelse på flere tusind rækker ville ellers skubbe alt andet ud af listen.

- Alt, der ikke vises her, står fortsat i historikken på den enkelte post.
- Ændringer fra før etape 1 vises ikke. En fortrydelse står ikke som sin egen række; den fortrudte ændring er mærket »Fortrudt«. Undtaget er
  fortrydelsen af en offentliggjort bogtekst: den er en almindelig handling i databasen og får sin egen række.
- Afgørelser i Kildepersonaer er ikke ændringssæt og har deres egen historik på skærmen.
- **Appen** sender ikke nummeret i dag. Det tilføjes i dens fælles skrivevej (`mobile/src/data/redaktionWrite.ts`) og i
  billedernes (`mediaDedup.ts`). Før den nye app er installeret, mangler ændringer fra telefonen; det står under listen, til det er sket.

### Den nye læsefunktion

`public.red_seneste_aendringer(p_foer_id bigint DEFAULT NULL, p_limit integer DEFAULT 20, p_noegle uuid DEFAULT NULL) RETURNS jsonb`

- Kun redaktion (ellers `42501`); `p_limit` 1-50 (ellers `22023`); `STABLE SECURITY DEFINER`; fast `search_path`. EXECUTE kun til `authenticated`.
- **Svar:** `{raekker: [{noegle, antal, antal_fortrudt, saet, andre_poster}], naeste_foer_id}`, nyeste først. Uden `p_noegle` er en række en handling: `antal` tæller
  alle dens ændringer, og `saet` er den nyeste. Med `p_noegle` foldes én handling ud, også en anden redaktørs: hver række er da én ændring med `antal` 1.
- `saet` bygges med den eksisterende `private.historik_side_json(…, NULL, NULL)`, så klienten bruger samme type som i `red_historik`.
- **Sidedeling:** en handling sorteres og afgrænses på sin nyeste ændrings id. `naeste_foer_id` er det id for sidens sidste række, og næste side er handlinger, hvis nyeste
  id er mindre. Grupperingen sker før afgrænsningen, så en handling aldrig deles mellem to sider. Med `p_noegle` gælder det samme for ændringernes egne id'er.
  Klienten fjerner gengangere på `noegle`, hvis en handling får flere ændringer, mens listen er åben.
- `andre_poster: [{type, id, findes}]`, højst 10, gælder den ændring, der står i `saet`. `historik_side_json` navngiver kun personer, godser, steder, organisationer
  og billeder, og mange knapper gemmer ikke, hvilken post de hører til. Familier, kilder, våben, linjer og slægter findes derfor med `private.historik_event_poster`
  og sættets eget subjekt. Klienten skriver »En familie«, »En kilde« osv. med link, når posten findes (`private.historik_post_findes`). Er der slet ingen post, står kun, hvad der skete.
- `change_set.summary` returneres aldrig, for den kan bære en slettet persons navn. Svaret kan nævne nulevende, præcis som `red_historik` i dag, og kun for redaktører.
- **Målt lokalt** med foreløbige forespørgsler på opdigtede data i prods størrelse fra 20/12 (6.000 sæt, 25.000 hændelser): 53-87 ms for en side og 51 ms for de 20 største
  sæt. Det allerførste kald i en ny forbindelse tog 578 ms. Krav (projektejeren 25/12, efter målingen i prod): højst 2 sekunder for det første kald i en ny forbindelse og højst 700 ms for de næste. Målt i prod 26/12 til 2,0 og 2,3 sekunder; projektejeren hævede samme dag kravet til højst 3 sekunder for det første kald.

Blokken følger `docs/database-current-state.md`: `schema.sql`, navngiven blok i `db-migrations.sql`, `red_*`-listen i `db-rls.sql`, verify-enhed, opgraderingstest,
tilbagerulning og runbook. Kørslen i prod kræver særskilt ja. Findes funktionen ikke, viser del B »Kunne ikke hentes«; resten af siden virker.

## 7. Byggeri og bevis

| PR | Indhold | Prod |
|---|---|---|
| **3a** | Den fælles beskrivelse, de nye lister, filtre i adressen, Forrige/Næste. Ligger i den nuværende menu | nej |
| **3b** | Læsefunktionen | ja, særskilt ja |
| **3c** | Den nye ramme, Overblik, søgning, telefonbredde og appens nummer | nej |

3c er én PR, fordi menuen ikke må have tomme pladser. Er noget galt efter 3c, rulles hjemmesiden tilbage; databasen kan stå. 3a og 3c rører `web/src/Redaktion.tsx` og
venter derfor på 2d (og 2e, #903). Skærmenes indhold flyttes ikke.

**Tests**

- Alle 15 punkter og den skjulte adresse kan nås fra den nye menu; gamle adresser åbner det samme som før (undtagen `/redaktion` og lister uden id).
- Liste → post → tilbage giver samme søgning, filter, sortering og plads. Forrige/Næste følger den åbnede liste, også når posten falder ud af filteret.
- Med kvalitetsarket som gemt valg åbner et link til en person stadig personen.
- Et filterskift i en liste, der står ved siden af en åben formular, bevarer teksten uden at spørge. I Kildepersonaer spørges der, før begrundelsen ryddes.
- Ugemt tekst giver advarslen ved menu, søgefeltet i toppen, Forrige/Næste, tilbageknap og link fra Overblik.
- For hver del af Overblik: henter, 0, tal og fejl ser forskellige ud, og én fejl påvirker ikke de andre.
- Hvert tal er lig antallet på den liste, linket åbner, også for forældre, der aldrig er afgjort (tom status).
- Fortryd fra Overblik: gemt, konflikt, allerede fortrudt, tabt svar og øvetilstand.
- Andre end redaktører får ingen opslag til Overblik. En gæst får ingen redaktionskode, og læsernes startpakke vokser ikke (`byg.test.mjs`).
- Databasen: gæst og medlem afvises; grænser; et sæt uden nummer og en fortrydelse vises ikke; en handling med flere sæt er én række, også når en anden handlings sæt ligger ind imellem, og kommer kun på én side;
  udfoldning viser alle dens sæt; delvist fortrudt tælles rigtigt; en familie og en kilde kommer med i
  `andre_poster`; siderne overlapper ikke; summary findes ikke i svaret.
- Skærmbilleder i 1280 og 390 px med opdigtede data.

**Færdigt, når** projektejeren i en prøveudgave, på computer og telefon, åbner redaktionen, finder sin seneste ændring og fortryder den, og når
læsernes tests er grønne. Prøven på den fælles beskrivelse er etape 4: godser og familier skal kunne tilføjes i arbejdsbordet uden ændringer i menu, søgning og lister.

## 8. Sammenhæng med andet arbejde

| Krav fra genimporten | Svar |
|---|---|
| Roadmapmål | Intet nyt trin; 7b omprioriteres ikke |
| Led i værdikæden | »Menneskelig afgørelse« |
| Slags leverance | Generel; ingen udgavenavne i menu eller lister |
| Værdi | Redaktøren ser, hvad der venter, og kan rette en fejl, uden at vide hvilken skærm den hører til |
| Færdigbevis | Afsnit 7 |
| Erstatter | Den gamle sidebjælke og de nuværende lister |

- **#916 (flere slægter):** dets kommende redaktions-del grupperer linjefiltre pr. slægt og fjerner det faste »Reventlow«. Den, der kommer
  sidst, bygger oven på den første; de to må ikke bygges samtidig.
- **#918 (rettet navn i lister)** er merget 25/12; 3a bygger listerne om oven på den.
- **#860:** R39-10, R39-11, R39-12 og resten af R39-08 er dækket her. R39-09 (over 1.000 henvisninger) kommer ikke op, fordi listen over kilder ikke
  viser et antal. R39-19 (appens tal er andre end hjemmesidens) hører til etape 7.
- **mobil:** kun nummeret på handlinger. Overblik og søgning i appen er etape 7.

## 9. Tal, der mangler

Færdige læseforespørgsler: [`2026-12-25-redaktion-etape3-tal.sql`](2026-12-25-redaktion-etape3-tal.sql). De skriver intet og viser kun antal, aldrig navne eller
tekster. Prøvet på en lokal testbase bygget af `schema.sql` og `db-rls.sql`. Køres på Mac'en som databasens ejer:

```bash
psql -X -d <base> -f docs/superpowers/specs/2026-12-25-redaktion-etape3-tal.sql
```

| Nr. | Spørgsmål | Hvad det afgør |
|---|---|---|
| 1 | Hvor mange poster er der af hver slags? | Om søgningen kan hente alt i browseren. Over ca. 5.000 i én slags: søg i databasen i stedet |
| 2 | Hvor mange er levende, private, ikke publicerede? | Om mærkerne fylder for meget i listen |
| 3 | Hvor mange forældrevalg mangler reelt? | Første linje i Overblik |
| 4 (køres sidst) | Hvor mange kildepersonaer venter, pr. status? | Er det langt over 100, føjes en optælling til blokken i 3b |
| 5 | Hvor mange billeder står i køen, og hvorfor? | Om bevidst skjulte billeder fylder linjen |
| 6 | Hvor mange godser mangler sted? | Om linjen er en opgave eller støj |
| 7 | Hvor mange organisationer har samme navn? | Etape 5's størrelse |
| 8 | Venter der filer eller forslag? | Om linjen vises |
| 9 | Hvor mange ændringer har et nummer, pr. slags? Hvor mange kan én handling have? | Bekræfter reglen og sammenlægningen i afsnit 6 |
| 10-11 | Hvor hurtig er »Seneste ændringer«? | Kravet på 700 ms |

**Svar fra prod 25/12** (kørt af projektejeren fra Mac'en):

| Nr. | Svar | Følge |
|---|---|---|
| 1 | 2.362 personer, 924 steder, 863 familier, 450 godser, 323 organisationer, 5 kilder, 3 våben | Alt er under 5.000, så søgningen kan ske i browseren |
| 2 | 140 ikke publicerede, hovedsagelig en skjult import | Mærket er kun oplysning. Importen må ikke rettes endnu, så Overblik tæller den ikke som en opgave |
| 3 | 80 personer med flere forældrepar, alle afklaret | Linjen viser »Ingen lige nu« |
| 4 | 45 forslag og 4 uafklarede | Ingen optælling i 3b |
| 5 | 208 af 217 billeder: 205 er offentliggjort med ukendte rettigheder, 3 er ikke offentliggjort | Linjen er reelt arbejde; bevidst skjulte billeder fylder næsten intet |
| 6 | 1 | En opgave, ikke støj |
| 7, 8 | Ingen organisationer med samme navn, ingen ventende filer, ingen forslag | Linjen om filer er skjult |
| 9 | 2 handlinger med nummer, hver med ét sæt | »Seneste ændringer« er næsten tom ved starten og siger hvorfor |
| 10-11 | 1.473 ms første gang, derefter 182 og 164 ms, målt på kun 2 sæt | Første kald må tage op til 2 sekunder, de næste højst 700 ms (besluttet 25/12). Målingen siger intet om en fuld side |

Lokalt koster en side med 20 ændringer 68 ms og en med 2 ændringer 43 ms, så det meste af tiden er fast. Det langsomme første kald i prod kunne ikke gentages lokalt (106 ms efter genstart af serveren).

Uenige datoer kan ikke tælles i SQL, fordi reglen ligger i `@daa/core`. Skønnet fra 22/12 er 22 fødsler og 26 dødsfald; tællingen hører til etape 6.

## 10. Spørgsmål til projektejeren

Alle er besvaret 25/12 og står også i `docs/decisions.md`.

| Nr. | Spørgsmål | Anbefaling | Svar |
|---|---|---|---|
| 1 | Hvad skal »Seneste ændringer« vise? | Kun det, nogen har gemt med en knap på hjemmesiden eller i appen | **Som anbefalet** (25/12) |
| 2 | Skal uenige datoer på Overblik nu? | Nej, først i etape 6, hvor de også kan afgøres | **Som anbefalet** (25/12) |
| 3 | Hvilken rækkefølge skal etape 3-6 have? | Brug etape 2 nogle dage; derefter 3, 4, 5, 6 som planlagt | **Rækkefølgen 3, 4, 5, 6** (25/12) |

**Valg truffet i designet; sig til, hvis de skal være anderledes**

- `/redaktion` åbner Overblik, og en liste åbner ingen post på forhånd. I dag åbnes den første person.
- Familier og Majorater er faner under Personer og Godser.
- Billedlinjen tæller også billeder, der er holdt tilbage med vilje, så tallet passer med køen under Billeder.
- Ingen »kun mine ændringer«, da der er én redaktør.

## 11. Risici

- **`Redaktion.tsx` er 4.773 linjer**, og flere åbne PR'er rører den. Kun ét spor ad gangen; 3a er lille nok til at blive merget hurtigt.
- **Tilbageknap og ugemt tekst.** I dag ser rammen kun stien, ikke det efter `?`. Rammen skal følge begge dele, uden at et filterskift lukker en åben formular.
- **Søgningen henter mange rækker første gang.** Den venter, til feltet bruges; nr. 1 i afsnit 9 viser, om det er nok.
