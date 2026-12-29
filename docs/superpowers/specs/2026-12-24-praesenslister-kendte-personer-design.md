# Præsenslister: én import, der opdaterer dem, vi har, og opretter dem, der er kommet til

Status: **retningen er godkendt af projektejeren 2026-12-25** (`docs/decisions.md`); punkterne i afsnit 10 er afgjort samme dag. Sag: #883. Bygger på
[konceptet](2026-12-24-praesenslister-koncept-design.md) og
[mangellisten](../../evidensbaseret-genimport/praesenslister-forundersoegelse/README.md#mangelliste).
Ingen DDL, SQL-udkast eller import, før 7b's første import er kørt i prod, og projektejeren har sagt særskilt ja.

## 1. Kort fortalt

En præsensliste handler mest om personer, der allerede er i databasen, men også om børn og ægtefæller, der er kommet til siden sidst. 7b's importvej kan
kun oprette en ny slægt: den skriver ikke oplysninger om personer, den ikke selv har oprettet, og den føjer ingen til en familie, vi har.

Forslaget er en ny slags import, **tillægget**. Én liste bliver til ét ark og én import med to dele:

1. **Opdatering:** listens oplysninger om kendte personer lægges ved siden af dem, vi har, med bog og side.
2. **Oprettelse:** nye børn og ægtefæller oprettes og knyttes til den familie, de hører til.

Næste liste ser resultatet af den forrige: en person, der blev oprettet fra liste 1, er kendt i liste 2 og bliver opdateret.
Intet, der står i forvejen, overskrives. Feltet »levende« ændres aldrig på en person, vi har.

## 2. Adgangskrav

| Krav (roadmap) | Svar |
|---|---|
| 1. Roadmapmål | 7a: en ny udgave af en slægt, vi har. Næste mål efter 7b's første import (projektejeren 2026-12-25). Det aktive mål (7b) ændres ikke |
| 2. Led i kæden | Identitet → fortolkning → promotion → publicering |
| 3. Generel / profil | Generel importart, der vælges i profildata. Udgaven er data |
| 4. Værdi | Slægter med en gammel stamtavle holdes ved lige. Redaktøren ser, hvilke bøger der siger hvad. Læseren får flere kilder på de afdøde |
| 5. Færdigbevis | Afsnit 9 |
| 6. Erstatter | `load_presens.R`; håndindtastning af listernes oplysninger i Redaktionen |
| 7. Reviewbudget | Spec: ét af første udkast og ét af denne udvidelse. Plan: ét. Kode: ét pr. PR, og ét ekstra med high på DDL'en |

## 3. Hvad der findes i dag

Læst i `schema.sql` på main (`554bc7caa`, igen på `b62b1c0fc`).

| Vej | Kan | Kan ikke |
|---|---|---|
| **7b's importvej** | Binde en kildepost til en kendt person (`kort_samme`), når personen er offentlig og død | Skrive oplysninger om personen bagefter. `kraev_egen_person` afviser i `fact_create`, `koen_rule`, `membership_create` og for hovedpersonen i `spouse_create`, `family_create` og `family_marriage` (`IMPORT_PERSON_FREMMED`). Undtagelsen er et familiebånd: en kendt, offentlig og død person kan blive ægtefælle i en familie, importen selv opretter |
| **1939-vejen** (`red_promote_interpretations_batch`) | Knytte en fortolkning til en påstand, der **allerede findes**, og som er ordret ens | Skrive en ny påstand. En anden ordlyd giver `EVIDENCE_PROMOTION_VALUE_MISMATCH`, og en påstand kan kun have én binding, så stamtavlens binding spærrer (`ALREADY_BOUND_OTHER`) |
| **Redaktionen** (`red_tilfoej_oplysning`) | Føje en påstand med bog og side til et faktum uden at røre konklusionen, også for nulevende | Pege på kildeposten. Hver oplysning er sit eget kald, og påstanden bliver redaktørens (`uforanderlig=false`), ikke bogens |
| `red_apply_reimport_canonical_delta` | Intet: funktionen er tom og stopper altid (`…_CANONICAL_DELTA_UNSUPPORTED`) | |

**Nye personer i en slægt, vi har,** standser hos 7b's skrivere fire forskellige steder:

| Tilfælde | Hvor det standser |
|---|---|
| Nyt barn af en kendt forælder | Ingen skriver føjer til en familie, der findes: `family_create` opretter altid en ny og kræver, at forælderen er importens egen |
| Ny ægtefælle til en kendt person | `spouse_create` kræver, at hovedpersonen er importens egen |
| Nyt barn af eller ny ægtefælle til en ny person | Vejen findes, men personen kan kun oprettes som død, og barnet kun i en slægt, importen selv har oprettet (`PERSON_FROM_PERSONA_SLAEGT_FREMMED`) |
| Ny person uden bånd til nogen, vi har | Oprettes ikke (N3) |

`creation_import_kontroller` afviser desuden enhver ændring af en række, importen ikke selv har skrevet, undtagen visningscachen. Den regel er god og beholdes.

## 4. Valget

| Tilgang | Vurdering |
|---|---|
| **A. Tillæg i 7b's vej, med opdatering og oprettelse i samme import** | **Valgt.** Genbruger skriveliste, kontrolsummer, godkendelse og samlet fortrydelse. Kræver nye skrivere, en ny måde at binde på og et eget udgivelsestrin |
| A2. To importer pr. liste: først opdatering, så oprettelse | To ark og to fortrydelser for den samme side i bogen, og den anden skal vente på den første |
| B. Udvid 1939-vejen | Den har ingen samlet fortrydelse og skriver ingen påstande; begge dele skulle bygges |
| C. Redaktionens funktioner i en løkke | Virker uden DDL, men mister sporet til kildeposten. Bruges kun til de få afgørelser, et menneske træffer i arket |
| D. Opret alle på ny og forbind med `samme_som` | Afvist i konceptet: mindst 114 dubletter og ingen nye personer |

## 5. Løsning

### Fælles

**T1. Importarten `tillaeg`.** Vælges i profilen. Mangler valget, gælder dagens regler, og 7b's resultat, kontrolsummer og kort er uændrede.
Et tillæg opretter aldrig en slægt eller en linje. De nye skrivere er søstre til 7b's; 7b's egne ændres kun, hvor det er nødvendigt.

**T8. Fra liste til forslag.** Løser mangel 4 og 7.

- Listerne er allerede læst og delt op, så der køres intet modeludtræk. Eksportens påstande går direkte ind som forslag, mærket som regelbaserede og med parserens version.
- **Et familiebånd bevises fra barnets post** (`relation.parent`). 7b's bevis, en sætning om børnene i forælderens egen post, findes ikke i en liste. I de seks lister står
  62 bånd kun i bogens overskrift. Barnets post er da det første bevis, og overskriften det næste: databasen kræver, at barnet selv optræder i det første.
- Båndet bevises for den forælder, der har sin egen post. Den anden følger af familien. Er forælderen kun nævnt i barnets post, er båndet et kort.
- Adoptiv-, pleje- og stedbørn kan ikke få en kildebinding med dagens regel, som kræver rollen »barn«. De er kort, og båndet oprettes uden binding.
- To skrivere skal udvides: `interpretation_accept` afviser i dag `relation.parent`, og skriveren for overskrifter kender ikke listernes slags.

### Opdatering

**T2. Binding til en kendt person.** Et nyt grundlag, `kendt_person`, kun i et tillæg. Det kræver, at personen findes, ikke er en kladde, er gruppens
kanoniske række, og at koblingen står i det godkendte ark. Personen må gerne være levende eller privat. Kildeposten skal ikke bevise en død.
`kort_samme` og dets krav er uændrede. Fejl nævner kun postnøglen, aldrig navn eller livsstatus. En person, et tidligere tillæg har
oprettet, er kendt på samme måde, når det tillæg er udgivet.

En ægtefælle uden egen post bindes i dag kun, når alle vedkommendes vielser er afgjort som familie (`IMPORT_VIELSE_IKKE_FAMILIE`), og dækningskontrollen kræver en afgørelse pr.
ægteskab i posten. I et tillæg afgøres vielsen i stedet i arket (T4), så begge krav skal have en egen regel for `kendt_person`.

**T3. Skriveren `tillaeg_faktum`.** Den skriver kun nye rækker, og arket udpeger faktummet med dets id:

| Udfald | Der skrives | Der røres ikke |
|---|---|---|
| Bekræftet | Påstand og kildehenvisning på det faktum, **der har den bekræftede værdi** | Konklusionen |
| Mere præcis (fuld dato, hvor vi havde et år; et mere fuldstændigt navn) | Det samme, på det faktum, vi har. Aldrig et nyt faktum | Konklusionen; en redaktør kan vælge om bagefter |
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

**T5. Ét ark.** Arket har en del for hvert udfald: bekræftet, mere præcist, nyt, ændret, nye personer og dødsfald. Hver del godkendes samlet. Hver modstrid og hver tvivl om en ny
person er sit eget kort. Godkendelsen bærer arkets kontrolsum og en kontrolsum af det, databasen havde, da arket blev lavet. Er en af dem ændret, stopper importen.
En afvist del skrives ikke, og den næste liste holdes kun op mod det, der er godkendt.

**T6. Fortrydelse.** Et tillæg består kun af nye rækker, og 7b's fortrydelse sletter netop importens nye rækker. Det skal bevises (afsnit 9) og har fire grænser:

- **Omvendt rækkefølge.** Har liste 2 lagt en påstand på et faktum eller en person fra liste 1, skal liste 2 fortrydes først. Et tillæg oven på en 7b-import spærrer på
  samme måde for at fortryde den; derfor venter det første tillæg til en sådan slægt, til fristen er udløbet.
- **Redaktørens valg.** Har en redaktør valgt en af listens påstande på et **gammelt** faktum, skal valget ændres tilbage først. Ændres konklusionen på et faktum, eller
  rettes en person, tillægget selv oprettede, lukker det fortrydelsen for altid.
- **Kendte familier.** Får en kendt familie et nyt barn, regner `import_vindue_vurder` hele familien med til importen. Retter en redaktør så forældrenes vielse, lukker
  fortrydelsen for altid, også når rettelsen sker under forberedelsen. For et tillæg skal reglen derfor kun se på importens egne rækker og egne personer.
- **Personsletning.** Slettes én af listens personer, lukker det fortrydelsen for hele tillægget.

**T7. Forberedelse og udgivelse.** En påstand på en kendt, afdød person kan ses, så snart den er skrevet, mens en ny person er skjult, til importen aktiveres. Skrev vi
begge dele undervejs, ville gæster se halve resultater. Derfor deles skrivningen i to:

| Trin | Der skrives | Hvad gæster og medlemmer ser |
|---|---|---|
| **Forberedt** (status `delvist skrevet`) | Kildeposter, fortolkninger, bindinger, nye personer (`staged`), deres egne oplysninger og familier, der kun har nye personer | Ingen ændring |
| **Udgivet** (én transaktion) | Sidste batch med alle påstande på kendte personer og alle bånd til kendte personer og familier; derefter `red_import_skrevet` og aktiveringen | Alt på én gang |

- **Hvorfor sådan:** en aktivering må kun have ét element, og efter `skrevet` afvises almindelige batches (`begin_import_kerne`). 7b's kø (`creation_import_udskudt`) kan kun rumme en
  offentlig ægtefælle i importens egen familie. Køres de tre kald i samme transaktion, skal hverken køen eller dækningskontrollen kende til noget, der venter.
- **Prøvet på SQL-niveau 2026-12-25** ([prøverne](../../evidensbaseret-genimport/praesenslister-forundersoegelse/proever/README.md)), med og uden nye personer: de tre kald går igennem i én
  transaktion, og aktiveringens tilladelse kan udstedes på forhånd.
- **Låsene skal tages først**, i låseordenens rækkefølge: importens række, fortryd/slet-låsen (delt) og stedstrukturens lås. Ellers tager aktiveringen dem efter batchens
  `samme_som`-lås, og udgivelsen går i baglås med en samtidig fortrydelse (`40P01`, set i prøven). Det kræver en lille serverfunktion, for klienten kan ikke tage dem selv.
- **Importprogrammet skal også ændres.** `apply_reimport.R` åbner og committer én transaktion pr. manifest, og `red_import_skrevet` kaldes særskilt. Til udgivelsen skal det kunne
  køre batch, `red_import_skrevet` og aktivering på samme forbindelse, også som prøvekørsel. Den vej er ikke prøvet.
- Fejler ét led, rulles hele udgivelsen tilbage.
- **Fristen på 14 dage** løber fra udgivelsen, som i 7b.
- **Skjul findes ikke som selvstændigt trin.** Det ville kun ramme de nye personer og lade påstandene på de kendte stå. En udgivet import fortrydes ved at køre skjul og fortrydelse i
  samme transaktion. Det er prøvet og kræver ingen ændring af overgangene; programmet afviser at køre skjul alene for et tillæg.
- Udgivelsen låser `change_set` for andre. Varigheden måles på kopien, før den bruges i prod.

### Oprettelse

**N1. Er personen ny?** En dublet er den dyreste fejl. »Ny« kræver, at ingen passer, hverken i **hele** databasen, også skjulte personer, kladder og andre slægter, eller blandt listens
andre nye personer (samme person kan have sin egen post og være nævnt som ægtefælle i en anden). Der prøves på fødselsdato, på navn hos samme forælder og på ægtefælle til samme
person. Samme fødselsdato alene, uden fælles navneled, forælder eller slægt, vises i arket, men er ikke et kort (rettet 2026-12-28). Ethvert andet træf bliver et kort, også når fødselsdatoerne er forskellige: en trykfejl på én dag må ikke give en dublet. Mangler fødselsdatoen, prøves også navnet alene. Prøven gentages ved skrivningen. En fejl nævner kun postnøglen.

**N2. Alle nye oprettes som levende og private**, også når listen viser en død (rettet 2026-12-28; før gjaldt det ikke de døde). Dødsdatoen skrives som en oplysning, og personen kommer på arkets
liste til redaktøren, som i N7. Så kan én fejl i bogen eller læsningen ikke gøre en nulevende synlig, og ingen dødsregel er nødvendig: Bardenfleths D1 ville gøre en 105-årig, som listen fører som levende,
synlig. Skrivningen af levende og privat genbruges.

**N3. Ingen løse personer.** En ny person skal have et bånd til en, vi har, direkte eller gennem en anden ny person i samme liste. Ellers er det et kort: redaktøren peger på
familien, eller posten sættes på listen over ikke oprettede.

**N4. Nyt barn.** Listen siger, hvem begge forældre er, når barnets post har en forældrenote, når bogen angiver, hvilket af forælderens ægteskaber barnet er af, eller når forælderen kun har ét
ægteskab i sin post. Det gælder alle 41 nye børn i afsnit 8. Nævner noten en forælder, der ikke kommer med, er det et kort; ægteskabet må ikke pege på en anden. Familien vælges sådan:

| Det, listen siger om forældrene | Familien |
|---|---|
| Begge, og de er et par i netop én familie hos os | Barnet føjes til den |
| Begge, og mindst den ene er ny | Den familie, N5 opretter; aldrig en ekstra |
| Begge, og de findes hos os, men ikke som par | Kort |
| Kun den ene, eller flere ægteskaber uden at det rette er nævnt | Kort, også når vi kun kender én familie |

- Barnet får listens slægt og farens linje, når barnet har sin egen post, og faren hører til slægten (`agnatic`). Går båndet gennem moren, er det et kort. Barnet får intet nummer i
  slægten, for listen har ingen numre, der svarer til stamtavlens.
- Adoptiv-, pleje- og stedbørn hører ikke til slægten (projektejeren 12/12) og får aldrig rollen »barn«. I første udgave er de kort og oprettes ikke (rettet 2026-12-28).

**N5. Ny ægtefælle.** Personen oprettes, og én ny familie får begge parter og vielsens oplysninger. Ægtefællen får ingen slægt.

**N6. Nye bånd kan ændre det, andre ser.** Virkningerne tælles **i databasen**, før og efter, og står i arket, familie for familie:

- **Familien lukkes for gæster og medlemmer.** `family_offentlig` kræver, at alle medlemmer er offentlige. Er barnet levende, skjules forældrenes vielse, familiens kilder og
  billeder af familien, og forældrenes »nævnt«-år (`visning_floruit`) kan skifte. Det er den gældende regel. **Den ændres for vielsen** (projektejeren 2026-12-25, afsnit 10): er begge
  ægtefæller offentlige, bliver vielsen stående for gæster. Ændringen er opgave B0 i planen og skal være i prod før N1-N7.
- **En afdød kan ses med en ny, tom familie.** En medlemsrække vises, når personen i rækken er offentlig, også når familien er skjult. Får en kendt, afdød person en levende ægtefælle eller
  et levende barn i en ny familie, kan gæster se, at familien findes, og dens nummer i rækken, men ikke hvem den er med. Sådan er det i dag for alle familier med en levende.
- **Stamtavlens kilde på børneflokken kan forsvinde.** For 2018-20 og 1939 (`relation-child-v1`) kræver reglen, at forælderen har netop én familie med børn, og den sammenligner alle
  børn i den. Både et ekstra barn og et barn i et **nyt** ægteskab gør derfor bindingen ugyldig. Alle forælderens bindinger tælles, uanset hvilken familie barnet får.
  7b's egen binding (`boerneklausul-v1`) ser kun på de børn, bogen nævner, og er upåvirket.
  Kom barnet til i den samme familie og har ingen post i stamtavlen, kan en redaktør forny bindingen bagefter med den eksisterende funktion. Kom det til i et nyt ægteskab, afvises
  fornyelsen (`H3_familie`); det sker også, når bogen siger »sønner« og barnet er en datter (`H4`). **Tillægget fornyer ikke selv:** det ville skrive på en anden bogs fortolkning, og bogen tæller færre børn end familien nu har. Arket skelner mellem de to.
  Fortrydes tillægget, gælder den gamle binding igen, fordi familien er som før; det skal bevises i testbasen.

De to regler om familien og kilden er prøvet i engangsdatabasen 2026-12-25: et levende barn i en kendt familie lukkede den, et levende barn i et nyt ægteskab gav en tom familie hos den
afdøde og fjernede kilden på den gamle, og et barn, der kun var forberedt (`staged`), lukkede også familien. Derfor må intet bånd til en kendt familie skrives før udgivelsen (T7).
Virkningen på billeder og »nævnt«-år er kun læst i koden. En ekstra familie med samme forældre er fravalgt: `relation_binding_state` kræver netop én
fælles familie, så vielsens kilde ville forsvinde.

**N7. Dødsfald.** Siger listen, at en person er død, og databasen, at vedkommende lever, skrives dødsdatoen, men personen bliver ved med at være skjult. Arket har en samlet
liste over dem. En redaktør registrerer døden bagefter. For en person, et tillæg har oprettet, er det to skridt: `red_set_levende(false)` og `red_set_privat(false)`. Indtil begge er gjort, er
også personens familier lukket. At gøre en person synlig er et menneskes afgørelse. Rettelsen lukker fortrydelsen af den import, der oprettede personen, så den venter helst, til
fristen er udløbet.

### Hvad der kommer med

| Fra listen | Med | Hvorfor |
|---|---|---|
| Navn, fødsel, død, titel, stilling | ja, også for nye personer | 7b's `fact_create` kan kun navn, fødsel og død, så `tillaeg_faktum` bruges til begge |
| Vielsens dato og sted | ja (T4) | |
| Fødested og dåbssogn | kun som tekst i påstanden (`vaerdi_tekst`), aldrig i `date_raw` | Stedet står på faktummet (`fact.sted_id`), ikke på påstanden. Et nyt sted på et kendt faktum er en ændring og et kort |
| Bånd fra en ny person | ja (N4, N5) | |
| Forælder eller vielse mellem to, vi har | kun kontrol | Mangler båndet hos os, er det et kort: et nyt bånd mellem kendte ændrer slægtskabet |
| Skilsmisse | kun kontrol | Har ingen afklaret plads i importen |
| Kaldenavn, »til«, ordener | nej; bliver i kildeposten | Har ingen afklaret plads i modellen |
| Bopæl | nej | Projektejeren 2026-12-24 |
| Biografitekst | nej | En liste giver ingen biografi, så der er ingen kladde, der kan udgives ved en fejl |

## 6. Nulevende

- **»Levende« ændres aldrig** på en person, vi har (N7). At databasen siger død, og listen siger levende, er ingen modstrid: listen gælder kun, da bogen udkom.
- **Næsten alle nye personer lever.** De er skjult for gæster og medlemmer og kan kun ses i Redaktionen, som andre nulevende.
- **En påstand har intet kladdefelt.** For en afdød, synlig person kan gæster se den, så snart den er skrevet. Derfor skrives den først i udgivelsen (T7), og hele arket skal
  være godkendt før. For en nulevende er den skjult, som personen er, men den bliver synlig med det samme, når en redaktør
  har gjort personen synlig (N7).
- **Før udgivelsens commit tælles som gæst og som medlem:** synlige personer, fakta, påstande, konklusioner, kildehenvisninger, familier, medlemsrækker og billeder, og svarene fra gæstefunktionerne
  (`public_person_facts`, `public_family_sources`, `public_person_kreds`, `public_slaegt_familier`), som går uden om tabellernes regler. Antallet må kun vokse med det, arket forudsiger for
  afdøde, og familier må kun forsvinde, når de står på arkets liste (N6). For nulevende skal væksten være 0; medlemsrækker for afdøde i en skjult familie (N6) tælles for sig.
- **Den ordrette post kan ikke slettes i dag.** Den ligger i `private`, hvor kun redaktionen kan se den, men personsletningen lader »bogens lag« stå. Beder en nulevende om at blive
  slettet, bliver posten liggende. Teksten står også i importens godkendelse (`reimport_authorization.authorized_elements`) og i hændelsen, der skrev den (`reimport_event.payload`),
  som ikke peger på nogen person og derfor ikke findes af sletningen.

**Det er en gældende beslutning, ikke en fejl** (rettet 2026-12-25; tidligere stod her, at det var et hul i invariant 8). Projektejeren besluttede 2026-11-14, at bogens lag bevares, også når en
»GDPR-slettet person« slettes helt (`docs/decisions.md`; [designet](2026-11-14-fuld-personsletning-design.md) §3); det gælder også bogtekst i importens fælles kvitteringer. Et krav om at slette teksten først ville altså ændre den beslutning, og det
kan kun projektejeren gøre. Grunden til at spørge igen er, at en præsensliste næsten kun handler om nulevende.

**Afgjort 2026-12-25: B, kun for præsenslister.** For stamtavler gælder beslutningen fra 2026-11-14 uændret. Tabellen viser, hvad der blev valgt imellem.

| Mulighed | Hvad det betyder for en nulevende, der vil slettes | Hvad det kræver |
|---|---|---|
| **A. Beslutningen gælder også lister** | Profilen forsvinder helt. Bogens post med navn, datoer og familie bliver i `private`. Gæster og medlemmer kan ikke se den; en redaktør kan, bl.a. i køen over kildepersoner (`red_source_persona_detail`) | Intet. Opgave B1 i planen udgår |
| **B. Teksten skal kunne slettes, før den første liste importeres** (valgt) | Både profilen og bogens tekst om personen forsvinder. Posten nævner ofte andre, og personen kan stå i andres poster; B1 skal have en regel for begge | B1: egen spec, databaseændring og prøve. Beslutningen fra 14/11 ændres for nulevende |
| **C. Som B, men sletningen bygges først, når nogen beder om det** | Som B, men personen skal vente, mens det bygges | Importen kan begynde. B1 skal så bygges under tidspres. Også her ændres beslutningen fra 14/11 for nulevende |

Slet ikke at gemme posten er fravalgt: så kan påstanden ikke føres tilbage til bogens linje, og kæden tager den ikke imod.

**Hvad B1 skal røre** (læst i `schema.sql` 2026-12-25, ikke prøvet; løsningen står i [B1's design](2026-12-25-sletning-af-bogtekst-design.md)):

- **Teksten** står i `verbatim_text` i fire tabeller: `source_record_occurrence`, `source_observation`, `source_observation_text` og `source_mention`. **Hele** posten står
  også i importens godkendelse (`reimport_authorization.authorized_elements`) og i hændelsen, der skrev den (`reimport_event.payload`). `interpretation.value` har dele af den.
- **Værnene** er bygget til det modsatte. De fire tabeller afviser enhver ændring og sletning (`reject_evidence_mutation`), og personsletningens liste over tabeller, den må åbne
  (`person_purge_tilladte_tabeller`), har med vilje ingen af bogens tekster. Fortrydelsen af en import lader dem også stå.
  `reimport_event` har sit eget værn (`reject_reimport_writer_mutation`); personsletningen må kun slette de hændelser, der bærer personens id, og godkendelsen bevares bevidst.
- **Afhængigheder:** forekomsten peger ikke selv på kildeposten; det gør `source_record_anchor_event`. Observationer og omtaler holdes desuden af `source_persona_mention`,
  `interpretation_observation`, `clause_disposition` og placeringerne. Kontrolsummer af teksten bliver tilbage (`physical_fingerprint`, `after_sha256`), og godkendelsens egen dækker den tekst, der skulle fjernes.
- **Andre i samme post:** en post nævner ofte ægtefælle, børn og forældre. Der skal en regel for, hvad der bliver stående om dem.

## 7. Forholdet til Bardenfleth

Bardenfleths databaseudkast (D1-D9) ligger på en egen gren og er ikke merget. Der er intet udkast til SQL her, fordi to udkast til de samme funktioner ville støde sammen.
Tillægget bygges **oven på** det.

| Emne | Hvem |
|---|---|
| Dødsregel og »kan leve« (D1, D2) | Bardenfleth. Tillægget har sin egen regel (N2), men ændrer de samme to skrivere og bygges oven på |
| Kilderække og profil (mangel 1) | Bardenfleths `opret-kilde.sql` genbruges, én gang pr. liste |
| Aktivering med en levende (D3) | Bardenfleth. Lister giver ingen biografi, så der er ingen kladde at springe over, men aktiveringen er den samme funktion |
| »Kan leve« for en ægtefælle, og en ny person i en slægt, vi har (mangel 3 og 3a) | Denne spec. Bardenfleths har udtrykkeligt ikke brug for det første |
| Binding til en kendt person (T2) | Denne spec. Rører `check_import_regel` og `red_apply_reimport_import_godkendelse`, som D1 og D2 også ændrer |
| Personsletning af den ordrette post (afsnit 6) | Fælles: de poster hos Bardenfleth, der kan handle om nulevende, rejser samme spørgsmål. Projektejerens valg af B gælder kun præsenslister |

## 8. Rækkefølge

1. 7b's første import er kørt i prod, og helst også dens fortrydelsesfrist på 14 dage.
2. Projektejeren har svaret i arket og afgjort punkterne i afsnit 10.
3. Bardenfleths databaseændringer er inde.
4. Personsletningen udvides, så bogens tekst fra en præsensliste også kan slettes (afsnit 6).
5. **Del 1, opdatering** (T1-T8; forberedelsen har her ingen nye personer): bygges og prøves i en syntetisk testbase med opdigtede personer.
6. **Del 2, oprettelse** (N1-N7): samme sted, oven på del 1.
7. Kilderække og profil for listen oprettes på en frisk lokal kopi, og listen prøves der. Den læses kun af et script, der viser antal og nøgler.
8. DDL i prod, kilderækken og derefter **Reventlow 2012-14**. Hvert skridt kræver et særskilt ja.
9. De fem ældre Reventlow-lister, én ad gangen.
10. Næste slægt: først dens stamtavle, så listerne fra den ældste til den nyeste.

Del 1 kan bruges alene, når en liste ikke har nye personer. Har den nye personer, venter den på del 2; ellers skal den læses ind to gange.

**Reventlow er en prøve på vejen, ikke det sted, listerne er mest værd.** Stamtavlen 2018-20 er nyere end alle seks lister, så de giver mest bekræftelser og
historik. **Den prøver heller ikke oprettelsen:** alle 114 personer findes allerede. Den store værdi er slægter med en gammel stamtavle; de skal først ind i databasen.

### Hvor mange nye? Reventlow, som om kun 1939 fandtes

Listerne er lagt oven på 1939 én ad gangen, i det lokale værktøj og ikke i databasen. Forælder og ægtefælle er som angivet i listen.

| Liste | Personer | Kendt i forvejen | Nye | Barn af en kendt | Barn af en ny | Gift med en kendt | Gift med en ny | Uden forælder i listen |
|---|---|---|---|---|---|---|---|---|
| 1997-99 | 84 | 30 | 54 | 15 | 11 | 13 | 10 | 5 |
| 2000-02 | 82 | 82 | 0 | 0 | 0 | 0 | 0 | 0 |
| 2003-05 | 80 | 80 | 0 | 0 | 0 | 0 | 0 | 0 |
| 2006-08 | 92 | 71 | 21 | 7 | 5 | 7 | 2 | 0 |
| 2009-11 | 85 | 84 | 1 | 0 | 0 | 1 | 0 | 0 |
| 2012-14 | 89 | 85 | 4 | 3 | 0 | 1 | 0 | 0 |
| I alt | | | **80** | 25 | 16 | 22 | 12 | 5 |

- 80 er en overgrænse: op til fem af dem burde stå i bogen fra 1939, og én har et muligt træf, som ikke er afgjort.
- De 25 børn af en kendt forælder er alle levende i listen. Hos 6 af dem har forælderen to ægteskaber i listen (N4).
- Hos 22 af de 25 er forælderen selv levende i listen, så familien allerede er skjult. Hos de sidste 3 kan barnet lukke den for gæster (N6).

## 9. Færdigbevis

- Alle påstande i eksporten af 2012-14 er enten skrevet eller står på en navngiven liste med grund. 0 forsvinder stille.
- `person`-rækkerne er uændrede, bortset fra præcis de `visning_*`-værdier, arket forudsagde. Ingen konklusion, der fandtes før, er ændret.
- Tællingen som gæst og medlem passer med arket, og for nulevende er den 0.
- Før udgivelsen er alt, gæster og medlemmer ser, uændret. Efter en fejl midt i udgivelsen er det også uændret.
- En opdigtet slægt med en gammel stamtavle og tre lister prøver oprettelsen: barn af kendte, barn af en ny, ægtefælle til en kendt og til en ny, barn af en forælder med to
  ægteskaber, et barn i et nyt ægteskab, en person uden bånd, en mulig dublet, et adoptivbarn (kort, oprettes ikke) og en person, der oprettes i liste 1, opdateres i liste 2 og dør i liste 3. Ingen person findes to gange.
- Tallene i tabellen i afsnit 8 er facit for planlæggeren, når den køres med 1939 som eneste stamtavle. Det sker lokalt og skriver ikke i databasen.
- Hver familie, der lukkes for gæster eller mister sin kilde på børneflokken, og hver ny tom familie hos en afdød stod i arket.
- En person født for mere end 105 år siden, som listen fører som levende, oprettes som levende og privat.
- En redaktørs rettelse af forældrenes vielse lukker ikke fortrydelsen af et tillæg, der kun føjede et barn til familien.
- Fortrydelse på kopien giver databasen tilbage: samme indholds-hash før og efter, bortset fra log og kildeposter.
- Opdaterer liste 2 personer, som liste 1 oprettede, venter den, til fristen for liste 1 er lukket. Derefter kan liste 2 fortrydes, og liste 1 afvises med `VINDUE_LUKKET`. Så længe fristen er åben, kan
  liste 1 fortrydes. En redaktørs valg stopper fortrydelsen med en forklaring.
- En opdigtet nulevende kan slettes, og den ordrette tekst fra listen findes bagefter ingen steder i databasen.
- En opdigtet liste med en levende, en privat, en afdød, en kladde og en `samme_som`-gruppe giver de rigtige afvisninger.
- 7b's tests og testvektorer er uændrede.

### Undersøgt i koden 2026-12-24

Læst i `schema.sql`. Rækkerne om udgivelse og aktivering er også kørt i en engangsdatabase 2026-12-25; resten skal bevises i testbasen.

| Led | Uden nye personer |
|---|---|
| Afslutning af en batch (`red_finalize_import_batch`) | Går. Den kræver ingen nye personer; de nye operationer skal registreres som de øvrige, bl.a. i `validate_reimport_authorization_payload`, `red_finalize_reimport` og `red_reimport_batch_result` |
| Dækning af hovedposter (`import_daekning`) | Går. En post er dækket, når den har en accepteret binding til en person, ny eller kendt |
| Dækning af klausuler | Går, når hver post er delt i klausuler som i 7b. Uden dem giver posten et hul, og importen kan ikke blive `skrevet` |
| Dækning af vielser | **Utæt.** Tælleren (`aegteskab_markoerer`) genkender ikke alle listernes vielser: 168 af 187 i de seks lister, 26 af 31 i 2012-14. 15 af de 19 oversete er et andet ægteskab, hvor bogen kun skriver »2°« og ikke gentager »G.«; ved 3 mangler skilletegnet før »G.«, og 1 har hverken tal eller »m.« lige efter »G.«. Målt på hele poster; databasen tæller pr. klausul, så tallet kan blive lidt anderledes. En overset vielse giver intet hul og ingen fejl |
| Status `skrevet` (`red_import_skrevet`) | Går. Den kræver en godkendelse og 0 huller, ikke nye personer |
| Udgivelse i én transaktion | Går i databasen, prøvet med og uden nye personer. Låsene skal tages først, ellers baglås, og importprogrammet skal ændres (T7) |
| Aktivering uden nye personer (`import_activate`) | Går. Den sætter `publiceret_at`, også når der er 0 personer og 0 biografier |
| Fortrydelse (`import_overgang_startstatus`) | Kun fra `delvist skrevet`, `skrevet` og `skjult igen`. Skjul og fortrydelse i samme transaktion går, så `publiceret` behøver ikke tilføjes (T7) |
| Fristen (`import_vindue_vurder`) | De 14 dage løber fra `publiceret_at`, som kun aktiveringen sætter; derfor har et tillæg et udgivelsestrin (T7). Vinduet lukker desuden ved ændring af tillæggets egne rækker. En redaktørs nye påstand på et faktum, tillægget oprettede, lukker det ikke, men fortrydelsen afviser den som en indgående henvisning |

**Følge for T4 og T5:** antallet af vielser i et tillæg kontrolleres mod eksportens egen liste og ikke kun mod databasens tæller. Skal tælleren rettes, er det en ændring af
7b's regel og dens Python-tvilling, og den skal prøves mod 7b's tal først.

## 10. Projektejeren afgør

| Punkt | Forslag |
|---|---|
| Skal tillægget være næste mål efter 7b, og skal det både opdatere og oprette? | **Afgjort 2026-12-25: ja** |
| **Afgjort 2026-12-25: B.** Gælder beslutningen fra 2026-11-14, om at bogens tekst bliver stående efter en sletning, også præsenslister (A, B eller C i afsnit 6)? | B. En liste handler næsten kun om nulevende. Svaret rammer også den første liste: 48 af de 89 i 2012-14 står som levende |
| Skal bekræftelser skrives, eller kun det nye og ændrede? | **Afgjort 2026-12-25: skriv dem.** Grunden: det er dem, der viser, hvor sikker en dato er |
| Må nye bånd ændre det, gæster ser (N6): en vielse, der skjules, og en afdød med en ny, tom familie? | **Afgjort 2026-12-25: vielsen skal blive ved med at være synlig**, når begge ægtefæller er offentlige. Den tomme familie følger reglen i dag |

## 11. Forslag til linje i `docs/decisions.md`, når punkterne i afsnit 10 er afgjort

»Et tillæg skriver kun nye rækker, ændrer ingen konklusioner og rører aldrig »levende« på en person, vi har. Alt, der kan ses, udgives i én transaktion efter et godkendt ark.
Nye personer oprettes altid som levende og private. (Dertil projektejerens valg mellem A, B og C om den ordrette post.)«
