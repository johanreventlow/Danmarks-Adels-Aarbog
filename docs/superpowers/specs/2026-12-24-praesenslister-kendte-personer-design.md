# Præsenslister: oplysninger om personer, vi allerede har

Status: **udkast**; ikke godkendt. Sag: #883. Bygger på [konceptet](2026-12-24-praesenslister-koncept-design.md) og
[mangellisten](../../evidensbaseret-genimport/praesenslister-forundersoegelse/README.md#mangelliste).
Ingen DDL, SQL-udkast eller import, før 7b's første import er kørt i prod, og projektejeren har sagt ja.

## 1. Kort fortalt

En præsensliste handler mest om personer, der allerede er i databasen. Importvejen fra 7b er bygget til det modsatte: den skriver kun
oplysninger om personer, den selv har oprettet. For Reventlow 2012-14, hvor alle 89 personer er kendte, ville importen derfor være **tom**, også hvis alle låse mod
nulevende blev åbnet.

Forslaget er en ny slags import, et **tillæg**. Det lægger listens påstande ved siden af dem, vi har, med bog og side. Det opretter ingen personer, ændrer
ingen konklusioner og rører aldrig feltet »levende«. Derfor kan det fortrydes samlet, med de grænser, der står i T6.

## 2. Adgangskrav

| Krav (roadmap) | Svar |
|---|---|
| 1. Roadmapmål | 7a: en ny udgave af en slægt, vi har. Det aktive mål (7b) ændres ikke. Placeringen afgør projektejeren |
| 2. Led i kæden | Identitet → fortolkning → promotion → publicering |
| 3. Generel / profil | Generel importart, der vælges i profildata. Udgaven er data |
| 4. Værdi | Redaktøren ser, hvilke bøger der siger hvad. Læseren får flere kilder på de afdøde, og huller fyldes |
| 5. Færdigbevis | Afsnit 9 |
| 6. Erstatter | `load_presens.R`; håndindtastning af listernes oplysninger i Redaktionen |
| 7. Reviewbudget | Spec: ét. Plan: ét. Kode: ét pr. PR, og ét ekstra med high på DDL'en |

## 3. Hvad der findes i dag

Læst i `schema.sql` på main (`554bc7caa`).

| Vej | Kan | Kan ikke |
|---|---|---|
| **7b's importvej** | Binde en kildepost til en kendt person (`kort_samme`), når personen er offentlig og død | Skrive oplysninger om personen bagefter. `kraev_egen_person` afviser i `fact_create`, `koen_rule`, `membership_create` og for hovedpersonen i `spouse_create`, `family_create` og `family_marriage` (`IMPORT_PERSON_FREMMED`). Undtagelsen er et familiebånd: en kendt, offentlig og død person kan blive ægtefælle i en familie, importen selv opretter |
| **1939-vejen** (`red_promote_interpretations_batch`) | Knytte en fortolkning til en påstand, der **allerede findes**, og som er ordret ens | Skrive en ny påstand. En anden ordlyd giver `EVIDENCE_PROMOTION_VALUE_MISMATCH`, og en påstand kan kun have én binding, så stamtavlens binding spærrer (`ALREADY_BOUND_OTHER`) |
| **Redaktionen** (`red_tilfoej_oplysning`) | Føje en påstand med bog og side til et faktum uden at røre konklusionen, også for nulevende | Pege på kildeposten. Hver oplysning er sit eget kald, og påstanden bliver redaktørens (`uforanderlig=false`), ikke bogens |
| `red_apply_reimport_canonical_delta` | Intet: funktionen er tom og stopper altid (`…_CANONICAL_DELTA_UNSUPPORTED`) | |

`creation_import_kontroller` afviser desuden enhver ændring af en række, importen ikke selv har skrevet, undtagen visningscachen. Den regel er god og beholdes.

## 4. Valget

| Tilgang | Vurdering |
|---|---|
| **A. Tillæg i 7b's vej** | **Anbefales.** Genbruger skriveliste, kontrolsummer, godkendelse og samlet fortrydelse. Kræver nye skrivere, en ny måde at binde på og egne regler for status |
| B. Udvid 1939-vejen | Den har ingen samlet fortrydelse og skriver ingen påstande; begge dele skulle bygges |
| C. Redaktionens funktioner i en løkke | Virker uden DDL, men mister sporet til kildeposten. Bruges kun til de få afgørelser, et menneske træffer i arket |
| D. Opret alle på ny og forbind med `samme_som` | Afvist i konceptet: mindst 114 dubletter og ingen nye personer |

## 5. Løsning

**T1. Importarten `tillaeg`.** Vælges i profilen. Skrivere, der opretter personer, familier, slægter eller medlemskaber, afviser i et tillæg. Mangler valget,
gælder dagens regler, og 7b's resultat, kontrolsummer og kort er uændrede.

**T2. Binding til en kendt person.** Et nyt grundlag, `kendt_person`, kun i et tillæg. Det kræver, at personen findes, ikke er en kladde, er gruppens
kanoniske række, og at koblingen står i det godkendte ark. Personen må gerne være levende eller privat. Kildeposten skal ikke bevise en død.
`kort_samme` og dets krav er uændrede. Fejl nævner kun postnøglen, aldrig navn eller livsstatus.

En ægtefælle uden egen post bindes i dag kun, når alle vedkommendes vielser er afgjort som familie (`IMPORT_VIELSE_IKKE_FAMILIE`), og dækningskontrollen kræver en afgørelse pr.
ægteskab i posten. I et tillæg afgøres vielsen i stedet i arket (T4), så begge krav skal have en egen regel for `kendt_person`.

**T3. Skriveren `tillaeg_faktum`.** Den skriver kun nye rækker, og arket udpeger faktummet med dets id:

| Udfald | Der skrives | Der røres ikke |
|---|---|---|
| Bekræftet | Påstand og kildehenvisning på det faktum, **der har den bekræftede værdi** | Konklusionen |
| Modstrid | Det samme, på det faktum, værdien strider mod. Kortet afgør, om en redaktør bagefter vælger om | Konklusionen |
| Nyt (intet faktum af typen) | Faktum, påstand, kildehenvisning og konklusion | |
| Ændret (stilling, titel) | Et **nyt** faktum med egen konklusion | Det gamle faktum |
| Bekræftet, men kun i stamtavlens prosa | Som »nyt«: der er intet faktum at lægge påstanden på | Prosaen |

- **Faktummet må ikke vælges af `person_visnings_fakt`.** En person kan have flere titler, og funktionen giver altid adelstitlen; en bekræftet »kammerherre« ville
  blive lagt på »greve«. Passer flere fakta, bliver det et kort.
- **»Intet faktum af typen«** prøves på hele `samme_som`-gruppen, ikke kun på den kanoniske række.
- Findes et faktum uden konklusion, eller er konklusionen trukket tilbage, bliver det et kort.
- Påstanden er bogens (`uforanderlig=true`). Kildehenvisningen rummer kun udgave og side, aldrig postens tekst, for den nævner ofte andre, der lever.
- **Udgaven skrives aldrig i datofelterne.** Ellers bliver bogens udgivelsesår til titlens dato i appen og til »nævnt«-år for en person uden livsdatoer.
- **Sporet til kildeposten** er en accepteret fortolkning og en række i `interpretation_promotion`, som for 7b's fakta. Der er regler for navn, titel, fødsel og død,
  men ingen for stilling (`person.occupation`); den skal oprettes. Listernes stillinger bliver faktatypen `erhverv`.
- **Udfaldet beregnes mod databasens fakta**, ikke kun mod udtrækket. Indlæsningen af stamtavlen lod `erhverv` blive i prosaen, og nogle stillinger ligger som `titel`.
  En stilling prøves derfor mod både `erhverv` og `titel`, før den regnes som ny; ellers står den der to gange.

**Visningen kan skifte, selv om ingen konklusion ændres:** et nyt navn, en ny titel eller en ny dato slår igennem i `person.visning_*`. Arket skal derfor vise hver
visning, der vil skifte, før og efter. En ny adelstitel er altid et kort, for den fortrænger en almindelig titel, men ikke en ældre adelstitel.

**T4. Vielser.** Dato og sted skrives som en påstand på familiens vielse, når begge parter er bundet, og netop én familie har dem som par.
Har familien intet vielsesfaktum, oprettes det med konklusion som »nyt«. Ellers et kort.

**T5. Godkendelse pr. udfald.** Arket godkendes samlet for bekræftet, nyt og ændret og med ét kort pr. modstrid. Godkendelsen bærer arkets kontrolsum og en
kontrolsum af det, databasen havde, da arket blev lavet. Er en af dem ændret, stopper importen.

**T6. Fortrydelse.** Et tillæg består kun af nye rækker, og 7b's fortrydelse sletter netop importens nye rækker. Det skal bevises (afsnit 9) og har fire grænser:

- **Omvendt rækkefølge.** Har liste 2 lagt en påstand på et faktum fra liste 1, skal liste 2 fortrydes først. Et tillæg oven på en 7b-import spærrer på samme måde for at
  fortryde den; derfor venter det første tillæg til en sådan slægt, til fristen er udløbet.
- **Redaktørens valg.** Har en redaktør valgt en af listens påstande på et **gammelt** faktum, skal valget ændres tilbage først. Er det konklusionen på et faktum, tillægget
  selv oprettede, lukker ændringen fortrydelsen for altid.
- **Personsletning.** Slettes én af listens personer, lukker det fortrydelsen for hele tillægget.
- **Fristen på 14 dage** regnes i dag fra aktiveringen, som et tillæg ikke har. Den skal regnes fra skrivningen.

**T7. Status.** `import_activate` og `import_hide` virker kun på importens egne personer og slægter. Et »skjult« tillæg ville altså stadig være synligt. Begge afviser derfor et tillæg:
det ender i `skrevet` og kan kun fortrydes. Fortrydelse fra `skrevet` er allerede tilladt.

### Hvad der kommer med

| Fra listen | I første tillæg | Hvorfor |
|---|---|---|
| Navn, fødsel, død, titel, stilling | ja | |
| Vielsens dato og sted | ja (T4) | |
| Fødested og dåbssogn | kun som tekst i påstanden | Stedet står på faktummet (`fact.sted_id`), ikke på påstanden. Et nyt sted på et kendt faktum er en ændring og et kort |
| Skilsmisse, forælder | kun kontrol | Et nyt familiebånd er en struktur, ikke en oplysning. For Reventlow er alle 89 personers bånd kendt |
| Kaldenavn, »til«, ordener | nej; bliver i kildeposten | Har ingen afklaret plads i modellen |
| Bopæl | nej | Projektejeren 2026-12-24 |
| Biografitekst | nej | En liste giver ingen biografi, så der er ingen kladde, der kan udgives ved en fejl |

## 6. Nulevende

- **»Levende« ændres aldrig** af et tillæg. Siger listen, at en person er død, og databasen, at vedkommende lever, bliver det et kort. Det omvendte er ingen
  modstrid: listen gælder kun, da bogen udkom.
- **Skrivning er udgivelse.** En påstand har intet kladdefelt. For en afdød, synlig person kan gæster se den, så snart den er skrevet. Derfor skal hele arket være
  godkendt **før** skrivningen. For en nulevende er den skjult, som personen er, men den bliver synlig med det samme, hvis en redaktør senere registrerer
  personen som død.
- **Før commit tælles som gæst og som medlem:** synlige personer, fakta, påstande, konklusioner, kildehenvisninger og familier, og svarene fra gæstefunktionerne
  (`public_person_facts`, `public_family_sources`, `public_person_kreds`), som går uden om tabellernes regler. Antallet må kun vokse med det, arket forudsiger for
  afdøde. For nulevende skal det være 0.
- **Den ordrette post kan ikke slettes i dag.** Den ligger i `private`, uden adgang for klienter, men personsletningen lader »bogens lag« stå. Beder en nulevende om at blive
  slettet, bliver posten liggende. Teksten står også i importens godkendelse (`reimport_authorization.authorized_elements`) og i hændelsen, der skrev den (`reimport_event.payload`),
  som ikke peger på nogen person og derfor ikke findes af sletningen. For døde er det et bevidst valg; for nulevende er
  det et hul i invariant 8.

**Krav før den første post om en nulevende skrives:** personsletningen udvides, så den kan fjerne eller overskrive den ordrette tekst alle steder, også i de
underordnede rækker i bogens lag (forekomst, observation, omtale). En post kan nævne flere
personer (ægtefælle, forældre), så der skal en regel for, hvad der bliver stående om de andre. Det er en egen databaseændring med egen spec og prøve. Alternativet er slet ikke at gemme
den ordrette post om nulevende, men så kan påstanden ikke føres tilbage til bogens linje, og kæden tager den ikke imod.

## 7. Forholdet til Bardenfleth

Bardenfleths databaseudkast (D1-D9) er på en egen gren og er ikke merget. Der er intet udkast til SQL her, fordi to udkast til de samme funktioner ville støde sammen.

| Emne | Hvem |
|---|---|
| Dødsregel, »kan leve« og aktivering med en levende (D1-D3) | Bardenfleth. **Et tillæg har ikke brug for dem** |
| Binding til en kendt person (T2) | Denne spec. Rører `check_import_regel` og `red_apply_reimport_import_godkendelse`, som D1 og D2 også ændrer: den, der kommer sidst, bygger oven på den anden |
| Personsletning af den ordrette post (afsnit 6) | Fælles: de poster hos Bardenfleth, der kan handle om nulevende, har samme hul |
| Nye børn og ægtefæller i en slægt, vi har (mangel 3 og 3a) | Senere spec, oven på D2. Bardenfleths egne lister har brug for den |

## 8. Rækkefølge

1. 7b's første import er kørt i prod, og helst også dens fortrydelsesfrist på 14 dage.
2. Projektejeren har svaret i arket, sagt ja til placeringen og afgjort punkterne i afsnit 10.
3. Personsletningen udvides (afsnit 6).
4. Plan og review. Skriverne bygges og prøves i en syntetisk testbase med opdigtede personer.
5. Prøve på en frisk lokal kopi. Den læses kun af et script, der viser antal og nøgler.
6. DDL i prod, og derefter tillægget **Reventlow 2012-14**. Hvert skridt kræver et særskilt ja.
7. De fem ældre lister, én ad gangen.

**Reventlow er en prøve på vejen, ikke det sted, listerne er mest værd.** Stamtavlen 2018-20 er nyere end alle seks lister, så de giver mest bekræftelser og
historik. Den store værdi er slægter med en gammel stamtavle; de skal først ind i databasen, og deres lister kræver også den senere spec i afsnit 7.

## 9. Færdigbevis

- Alle påstande i eksporten af 2012-14 er enten skrevet eller står på en navngiven liste med grund. 0 forsvinder stille.
- `person`-rækkerne er uændrede, bortset fra præcis de `visning_*`-værdier, arket forudsagde. Ingen konklusion, der fandtes før, er ændret.
- Tællingen som gæst og medlem passer med arket, og for nulevende er den 0.
- Fortrydelse på kopien giver databasen tilbage: samme indholds-hash før og efter, bortset fra log og kildeposter.
- To lister efter hinanden kan fortrydes i omvendt rækkefølge, og den forkerte rækkefølge afvises. En redaktørs valg stopper fortrydelsen med en forklaring.
- En opdigtet nulevende kan slettes, og den ordrette tekst findes bagefter ingen steder.
- En opdigtet liste med en levende, en privat, en afdød, en kladde og en `samme_som`-gruppe giver de rigtige afvisninger.
- 7b's tests og testvektorer er uændrede.

### Undersøgt i koden 2026-12-24

Læst i `schema.sql`, ikke kørt; det skal bevises i testbasen.

| Led | Uden nye personer |
|---|---|
| Afslutning af en batch (`red_finalize_import_batch`) | Går. Den kræver ingen nye personer; de nye operationer skal registreres som de øvrige, bl.a. i `validate_reimport_authorization_payload`, `red_finalize_reimport` og `red_reimport_batch_result` |
| Dækning af hovedposter (`import_daekning`) | Går. En post er dækket, når den har en accepteret binding til en person, ny eller kendt |
| Dækning af klausuler | Går, når hver post er delt i klausuler som i 7b. Uden dem giver posten et hul, og importen kan ikke blive `skrevet` |
| Dækning af vielser | **Utæt.** Tælleren (`aegteskab_markoerer`) genkender ikke alle listernes vielser: 168 af 187 i de seks lister, 26 af 31 i 2012-14. 15 af de 19 oversete er et andet ægteskab, hvor bogen kun skriver »2°« og ikke gentager »G.«; ved 3 mangler skilletegnet før »G.«, og 1 har hverken tal eller »m.« lige efter »G.«. Målt på hele poster; databasen tæller pr. klausul, så tallet kan blive lidt anderledes. En overset vielse giver intet hul og ingen fejl |
| Status `skrevet` (`red_import_skrevet`) | Går. Den kræver en godkendelse og 0 huller, ikke nye personer |
| Fristen (`import_vindue_vurder`) | De 14 dage løber aldrig, for `publiceret_at` er tom. Vinduet lukker kun ved ændring af tillæggets egne rækker. En redaktørs nye påstand på et faktum, tillægget oprettede, lukker det ikke, men fortrydelsen afviser den som en indgående henvisning |

**Følge for T4 og T5:** antallet af vielser i et tillæg kontrolleres mod eksportens egen liste og ikke kun mod databasens tæller. Skal tælleren rettes, er det en ændring af
7b's regel og dens Python-tvilling, og den skal prøves mod 7b's tal først.

## 10. Projektejeren afgør

| Punkt | Forslag |
|---|---|
| Skal tillægget være næste mål efter 7b? | Ja, og før nye børn og ægtefæller |
| Skal bekræftelser skrives, eller kun det nye og ændrede? | Skriv dem: det er dem, der viser, hvor sikker en dato er |
| Må den ordrette post om en nulevende gemmes i `private`, når personsletningen først er udvidet, så den kan fjernes? | Ja, men ikke før |

## 11. Forslag til linje i `docs/decisions.md` efter ja

»En præsensliste om personer, vi har, indlæses som et tillæg: kun nye påstande med bog og side, ingen ændrede konklusioner og aldrig en ændring af »levende«.
Hele arket godkendes før skrivningen, for skrivning er udgivelse. Den ordrette post om en nulevende gemmes først, når personsletningen kan fjerne den.«
