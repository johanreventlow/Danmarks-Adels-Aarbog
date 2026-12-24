# Præsenslister: oplysninger om personer, vi allerede har

Status: **udkast**; ikke godkendt. Sag: #883. Bygger på [konceptet](2026-12-24-praesenslister-koncept-design.md) og
[mangellisten](../../evidensbaseret-genimport/praesenslister-forundersoegelse/README.md#mangelliste).
Ingen DDL, SQL-udkast eller import, før 7b's første import er kørt i prod, og projektejeren har sagt ja.

## 1. Kort fortalt

En præsensliste handler mest om personer, der allerede er i databasen. Importvejen fra 7b er bygget til det modsatte: den skriver kun om
personer, den selv har oprettet. For Reventlow 2012-14, hvor alle 89 personer er kendte, ville importen derfor være **tom**, også hvis alle låse mod
nulevende blev åbnet.

Forslaget er en ny slags import, et **tillæg**. Det lægger listens påstande ved siden af dem, vi har, med bog og side. Det opretter ingen personer, ændrer
ingen konklusioner og rører aldrig feltet »levende«. Derfor kan det fortrydes samlet.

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
| **7b's importvej** | Binde en kildepost til en kendt person (`kort_samme`), når personen er offentlig og død | Skrive om personen bagefter. `kraev_egen_person` afviser i `fact_create`, `koen_rule`, `family_create`, `family_marriage`, `membership_create`, `spouse_create` og `udskyd_partner` (`IMPORT_PERSON_FREMMED`) |
| **1939-vejen** (`red_promote_interpretations_batch`) | Knytte en fortolkning til en påstand, der **allerede findes**, og som er ordret ens | Skrive en ny påstand. En anden ordlyd giver `EVIDENCE_PROMOTION_VALUE_MISMATCH`, og en påstand kan kun have én binding, så stamtavlens binding spærrer (`ALREADY_BOUND_OTHER`) |
| **Redaktionen** (`red_tilfoej_oplysning`) | Føje en påstand med bog og side til et faktum uden at røre konklusionen, også for nulevende | Pege på kildeposten. Hver oplysning er sit eget kald, og påstanden bliver redaktørens (`uforanderlig=false`), ikke bogens |
| `red_apply_reimport_canonical_delta` | Intet: funktionen er tom og stopper altid (`…_CANONICAL_DELTA_UNSUPPORTED`) | |

`creation_import_kontroller` afviser desuden enhver ændring af en række, importen ikke selv har skrevet, undtagen visningscachen. Den regel er god og beholdes.

## 4. Valget

| Tilgang | Vurdering |
|---|---|
| **A. Tillæg i 7b's vej** | **Anbefales.** Genbruger skriveliste, kontrolsummer, godkendelse og samlet fortrydelse. Kræver to nye skrivere og en ny måde at binde på |
| B. Udvid 1939-vejen | Den har ingen samlet fortrydelse og skriver ingen påstande; begge dele skulle bygges |
| C. Redaktionens funktioner i en løkke | Virker uden DDL, men mister sporet til kildeposten. Bruges kun til de få afgørelser, et menneske træffer i arket |
| D. Opret alle på ny og forbind med `samme_som` | Afvist i konceptet: mindst 114 dubletter og ingen nye personer |

## 5. Løsning

**T1. Importarten `tillaeg`.** Vælges i profilen. Skrivere, der opretter personer, familier, slægter eller medlemskaber, afviser i et tillæg. Mangler valget,
gælder dagens regler, og 7b's resultat, kontrolsummer og kort er uændrede.

**T2. Binding til en kendt person.** Et nyt grundlag, `kendt_person`, kun i et tillæg. Det kræver, at personen findes, ikke er en kladde, er gruppens
kanoniske række, og at koblingen står i det godkendte ark. Personen må gerne være levende eller privat. Kildeposten skal ikke bevise en død.
`kort_samme` og dets krav er uændrede. Fejl nævner kun postnøglen, aldrig navn eller livsstatus.

**T3. Skriveren `tillaeg_faktum`.** Den skriver kun nye rækker:

| Udfald | Der skrives | Der røres ikke |
|---|---|---|
| Bekræftet | Påstand og kildehenvisning på det faktum, der vises (`person_visnings_fakt`) | Konklusionen |
| Modstrid | Det samme. Kortet i arket afgør, om en redaktør bagefter vælger om | Konklusionen |
| Nyt (intet faktum af typen) | Faktum, påstand, kildehenvisning og konklusion | |
| Ændret (stilling, titel) | Et **nyt** faktum med egen konklusion og listens udgave som datering | Det gamle faktum |

Findes et faktum uden konklusion, eller er konklusionen trukket tilbage, stopper posten til et kort; der gættes ikke. Påstanden er bogens
(`uforanderlig=true`). Kildehenvisningen rummer kun udgave og side, aldrig postens tekst, for den nævner ofte andre, der lever.

**T4. Vielser.** Dato og sted skrives som en påstand på familiens vielse, når begge parter er bundet, og netop én familie har dem som par. Ellers et kort.

**T5. Godkendelse pr. udfald.** Arket godkendes samlet for bekræftet, nyt og ændret og med ét kort pr. modstrid. Godkendelsen bærer arkets kontrolsum og en
kontrolsum af det, databasen havde, da arket blev lavet. Er en af dem ændret, stopper importen.

**T6. Fortrydelse.** Et tillæg består kun af nye rækker, så 7b's fortrydelse burde kunne slette dem samlet og lade cachen regne sig om. Det skal bevises
(afsnit 9). Har en redaktør valgt en af listens påstande, afviser fortrydelsen med den eksisterende kontrol af indgående henvisninger; valget skal
ændres først.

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
- **Skrivning er udgivelse.** En påstand har intet kladdefelt. For en afdød, synlig person kan gæster se den, så snart den er skrevet; for en nulevende er den
  skjult, som personen er. Derfor skal hele arket være godkendt **før** skrivningen, ikke efter.
- **Før commit tælles som gæst og som medlem:** antallet af synlige personer, fakta, påstande, konklusioner, kildehenvisninger og familier må kun vokse med det antal,
  arket forudsiger for afdøde. For nulevende skal det være 0.
- **Kildeposten om en nulevende** ligger i `private`, uden adgang for klienter. To ting skal afgøres, før den første skrives:
  - Personsletningen lader »bogens lag« stå. For en nulevende, der beder om at blive slettet, bliver den ordrette post altså liggende.
  - Fortrydelsen lader også kildeposten stå, og når bindingen er væk, viser intet længere, hvem den handler om.

  Forslag: i et tillæg slettes kildeposten sammen med personen, og fortrydelsen beholder bindingen mellem post og person i sin kopi.

## 7. Forholdet til Bardenfleth

Bardenfleths databaseudkast (D1-D9) er på en egen gren og er ikke merget. Der er intet udkast til SQL her, fordi to udkast til de samme funktioner ville støde sammen.

| Emne | Hvem |
|---|---|
| Dødsregel, »kan leve« og aktivering med en levende (D1-D3) | Bardenfleth. **Et tillæg har ikke brug for dem** |
| Binding til en kendt person (T2) | Denne spec. Rører `check_import_regel` og `red_apply_reimport_import_godkendelse`, som D1 og D2 også ændrer: den, der kommer sidst, bygger oven på den anden |
| Nye børn og ægtefæller i en slægt, vi har (mangel 3 og 3a) | Senere spec, oven på D2. Bardenfleths egne lister har brug for den |

## 8. Rækkefølge

1. 7b's første import er kørt i prod, og helst også dens fortrydelsesfrist på 14 dage.
2. Projektejeren har svaret i arket, sagt ja til placeringen og afgjort punkterne i afsnit 10.
3. Plan og review. Skriverne bygges og prøves i en syntetisk testbase med opdigtede personer.
4. Prøve på en frisk lokal kopi. Den læses kun af et script, der viser antal og nøgler.
5. DDL i prod, og derefter tillægget **Reventlow 2012-14**. Hvert skridt kræver et særskilt ja.
6. De fem ældre lister, én ad gangen.

**Reventlow er en prøve på vejen, ikke det sted, listerne er mest værd.** Stamtavlen 2018-20 er nyere end alle seks lister, så de giver mest bekræftelser og
historik. Den store værdi er slægter med en gammel stamtavle; de skal først ind i databasen, og deres lister kræver også den senere spec i afsnit 7.

## 9. Færdigbevis

- Alle påstande i eksporten af 2012-14 er enten skrevet eller står på en navngiven liste med grund. 0 forsvinder stille.
- `person`-rækkerne er uændrede, bortset fra visningscachen; ingen konklusion, der fandtes før, er ændret.
- Tællingen som gæst og medlem passer med arket, og for nulevende er den 0.
- Fortrydelse på kopien giver databasen tilbage: samme indholds-hash før og efter, bortset fra log og kildeposter.
- En redaktørs valg af en af listens påstande får fortrydelsen til at stoppe med en forklaring.
- En opdigtet liste med en levende, en privat, en afdød, en kladde og en `samme_som`-gruppe giver de rigtige afvisninger.
- 7b's tests og testvektorer er uændrede.

**Skal måles i planen, før noget bygges:** om `red_finalize_import_batch`, dækningskontrollen (`import_daekning`) og aktiveringen kan gennemføres for en import uden nye
personer og slægter, og om fortrydelsesvinduet (`import_vindue_vurder`), der i dag udgår fra importens egne personer, virker, når der ingen er.

## 10. Projektejeren afgør

| Punkt | Forslag |
|---|---|
| Skal tillægget være næste mål efter 7b? | Ja, og før nye børn og ægtefæller |
| Skal bekræftelser skrives, eller kun det nye og ændrede? | Skriv dem: det er dem, der viser, hvor sikker en dato er |
| Må den ordrette post om en nulevende gemmes i `private`, og slettes den sammen med personen? | Ja til begge |

## 11. Forslag til linje i `docs/decisions.md` efter ja

»En præsensliste om personer, vi har, indlæses som et tillæg: kun nye påstande med bog og side, ingen ændrede konklusioner og aldrig en ændring af »levende«.
Hele arket godkendes før skrivningen, for skrivning er udgivelse. Kildeposten om en nulevende slettes sammen med personen.«
