# Ahlefeldt (DAA 1929) gennem importvejen: tillæg til specen for ældre udgaver

Status: udkast, ikke reviewet. Tillæg til [specen for Bardenfleth](2026-12-24-ny-udgave-bardenfleth-design.md); her står kun det, der er anderledes i 1929.
Beslutning: `docs/decisions.md` 2026-12-24. Målinger: [forundersøgelsen](../../evidensbaseret-genimport/ahlefeldt-forundersoegelse/README.md).
Bogtekst, navne og adresser på mulige nulevende står ikke her.

## 1. Kobling til roadmappen

| Spørgsmål | Svar |
|---|---|
| Roadmapmål | Forberedelse af næste slægt efter 7b og Bardenfleth. Det aktive mål (7b) er uændret |
| Led i værdikæden | Kilde og tekst → klausuler → udtræk → personer → familier → aktivering |
| Leverancetype | Udgavens egne data og profiler. Fælles kode får kun valgfri argumenter |
| Værdi | 1.380 poster fra en udgave, databasen ikke har |
| Færdigbevis | Afsnit 6 |
| Erstatter | Håndoprettelse i Redaktionen. Ingen eksisterende vej fjernes |

## 2. Bærende valg

1. **Ingen ny databasekode ud over Bardenfleths D1-D9.** Det, importen ikke kan udtrykke, er 1 ægtefælle, 11 dubletter og mødrene til 22 børn. Det
   rettes i Redaktionen efter aktiveringen ud fra en navngiven liste. En databaseregel til hver ville koste mere end arbejdet.
2. **Ingen post udelades stiltiende.** Alt, der ikke kommer med i selve importen, står i afsnit 4 med antal.
3. **Listerne afgøres af Claude** med bogens tekst som bevis. Projektejeren godkender dem samlet ved sha256 og får kun de reelle tvivl (afsnit 5).
4. **Fælles filer:** uden de nye argumenter er resultatet uændret, og Bardenfleths låste facitter er beviset. Intet merges, før Bardenfleths udtræk er
   kørt, fordi deres godkendte manifest binder filerne.

## 3. Ændringer i værktøjet

| # | Forhold i 1929 | Løsning | Fil |
|---|---|---|---|
| V1 | `flok_s1`, `flok_s4` og `model_tilladelse` deler op uden form og rettelser | Alle tre får `form` og `rettelser` og kalder én fælles hjælper, så de ikke kan blive uenige om opdelingen | fælles |
| V2 | Linjer har romertal (I-XV) | Nøglen `AH-<linje>.<slægtled>.<flok>-<nr>`. `flok_s1` må tage et romertal som linje, når formen er `fortloebende` | fælles |
| V3 | `flok_s4` bruger linjen `I` til 1948's ældre slægtsfølge | Reglen gælder kun, når der er en indledningsfil. 1929 har ingen, og linje I er en almindelig linje | fælles |
| V4 | `flok_s4` finder overskrifter med de klassiske mønstre | Overskrifterne tages fra formens egen tolkning (`FORMER[form]`) | fælles |
| V5 | Ingen overskrift `Stamtavle` | Slægtsteksten går til første linjeoverskrift | fælles |
| V6 | Positivlisten udelukker altid mulige nulevende | Et kildebundet valg i `model-leverandoerer.json`, slået fra som standard. Kun kilden for 1929 har det (projektejeren 24/12). Bardenfleths liste skal have samme sha256 og 90/6 som før | fælles |
| V7 | Delte ord | `--saml-orddeling` med udgavens liste | findes |
| V8 | Forkortelser i 1929 | Egen fil med klausulregler: de klassiske plus fire militære | data |
| V9 | Vielser, hvor klausulens antal ikke er databasens (26 poster) | Listen gennemgås mod klausulerne; hver bliver et kort med svar på forhånd | data |

Ægteskabet på en post bruges kun, hvor bogen har en kursiv overskrift. Børn uden overskrift får intet ægteskab i nøgler eller placering, så `flok_s4`'s
sammenligning af overskrift og adresse holder uændret.

## 4. Personer og familier

| Forhold | Antal | I importen | Bagefter |
|---|---|---|---|
| Ægtepar, hvor begge har en post | 43 | Ægtefællen peger på den andens post (`klynge`). Vielsen tages fra den post, der har børnene, ellers mandens; den anden vielse får `opret_ikke` | Intet |
| Samme mand gift to gange med samme kvinde, i én post | 1 | Den første vielse bæres, den anden får `opret_ikke`. Serveren kan kun binde en vielse til et par med én familie | Den anden vielse tilføjes |
| Ægtefælle uden egen post, der står i to poster | 11 | To personer. En klynge kræver en hovedpost, og D8 finder personen gennem posten, så ingen af dem kan bruges | 11 »samme person« |
| Stamfader med kort post i den ældre linje og fuld post i sin egen | 14 | D8: den korte peger på den fulde | Intet |
| Mulige nulevende slægtsmedlemmer | 60 | D2: oprettes levende og skjult | Intet |
| Ægtefælle, der kan leve | 1 | `opret_ikke`. Tillægget kan kun oprette ægtefæller som døde, og hun må ikke blive synlig | Oprettes levende og skjult |
| Dødskort | 390 | `afdoed`, med bogens bevis pr. person | Intet |
| Børn, hvor den kursive overskrift siger moderen | 237 overskrifter | D5 | Intet |
| Børn uden kursiv overskrift, far gift flere gange, moderen nævnt i den fede titel | 22 i 10 flokke | Kun faderen | Moderen tilføjes. En regel på efternavn kan ikke skelne i 2 af flokkene |
| Børn, hvor bogen ikke siger hvilken hustru | 17 i 3 flokke | Kun faderen | Intet; det er bogens viden |

Der er 391 kort om døde: de 390 og ægtefællen, der kan leve. En vielse uden dato, eller hvor de to poster giver forskellig dato, følger den bærende
post; to kendte uenigheder i bogen (IV.3.-.3 og VIII.7.-.1) noteres på listen.

**Dubletter mod databasen** findes først på prøvekopien, med kandidatgaten. 16 Reventlow-ægtefæller i bogen er ventede træf. Kun afdøde sammenlignes af
en model; for andre bruges gatens tal og nøgler.

## 5. Spørgsmål til projektejeren (blokerer ikke klargøringen)

1. III.9.I.4 og XII.8.-.6 er formentlig samme kvinde, men bogen giver hende to forældrepar. Anbefaling: begge oprettes, og forbindelsen venter på svaret.
2. Samlet godkendelse af listerne ved sha256.
3. DDL, profil og kilderække i prod, og importstart. Først efter 7b og Bardenfleth.

## 6. Rækkefølge og bevis

1. **V1-V6 på egen gren.** Bevis: Bardenfleths facitter uændret, og alle 1.380 poster fra 1929 gennem S1 og placering uden fejl.
2. **Positivlisten låses** med sha256 og antal i `model-leverandoerer.json`.
3. **Udtræk med Claude** (ca. 3.000 kald, forhåndsgodkendt) med et foreløbigt kilde-id. `genbind_svar.py` binder svarene om, når kilden findes. Det kræver, at
   tekst, poster og klausuler er ens, så 1-2 skal være låst først, ellers bruges kvoten to gange. En prøve på 20 poster køres før resten.
4. **Krydstjek** mod det første udtræk: hver uenighed om fødsel, død, vielse eller børn ses efter i bogens tekst.
5. **Syntetisk base:** hver række i afsnit 4 prøves med opdigtede personer gennem hele kæden, inklusive fortryd: indbyrdes par, dobbeltvielse, delt
   ægtefælle, stamfader, mulig nulevende, barn uden overskrift.
6. **Prøvekopi af prod,** når 7b og Bardenfleth er inde: dubletter, tid og en anonym læsning. Kravet er 0 synlige levende.

**Størrelse:** importen er ca. 15 gange Bardenfleths og omtrent fordobler databasen. Prøvekopien skal vise, at hvert trin holder sig under prods grænse på
2 minutter, og at de anonyme opslag holder 3 sekunder. Kan aktiveringen ikke det i ét, deles importen efter linje; så skal par på tværs af linjer
bindes til en person, der allerede er i databasen (`kort_samme`), og det prøves særskilt.

## 7. Ikke-mål

- Ingen ændring af prod, synlighedsregler eller apps.
- Ingen rettelse af bogens fejl i importen. De rettes bagefter som redaktionelle konklusioner med bogens påstand bevaret.
- Ingen import af DAA 1982-84.
- Supplementet i »Tilføjelser og Rettelser« (PDF-side 886, én person) kommer ikke med i importen; det tilføjes i Redaktionen med sin egen side som kilde.
