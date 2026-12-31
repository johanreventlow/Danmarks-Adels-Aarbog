# Nye børn og ægtefæller i et tillæg: byggeplan

**Mål:** Én import af en præsensliste opdaterer dem, vi har, og opretter de børn og ægtefæller, der er kommet til. Ingen gæst kan på noget tidspunkt se
en person, som importen har oprettet.

**Designet** er N1-N7 i [specen](../specs/2026-12-24-praesenslister-kendte-personer-design.md). Reglerne gentages ikke her; planen siger, hvor de er
forældede, og hvad der bygges. **Grundlaget** er [tillægskernen](2026-12-26-tillaegskerne.md) (blokken `tillaeg-kerne`, PR #976), læst i koden ved
`a07de0ae6`. Den er i prod siden 31/12 (§136). Siden er også slægtsnavnene i mandslinjen kommet i prod (§137), og blokken bygger nu oven på dem.

## Adgangskrav

Roadmapmål: genimport, der bevarer det, redaktionen har. Led: promotion og udgivelse. Slags: generel evne; det særlige for en liste står i dens profil og ark. Værdi: redaktøren skal ikke
oprette børn og ægtefæller i hånden; læseren ser ingen forskel, så længe personerne lever. Erstatter: netop det håndarbejde. Færdigbevis: en opdigtet slægt med to lister går hele vejen (opgave 12), og en rigtig liste går
igennem på en frisk lokal kopi. Modenhed nu: *specificeret*; efter opgave 12: *integreret ende-til-ende*. Reviewbudget: én runde pr. opgave (opus), opgave 1-9 også én runde Codex `high`, hele grenen én runde (fable).

## Holder designet?

N3, N5, N6 og N7 holder. Resten er ændret eller mangler:

| Punkt | Hvad er galt |
|---|---|
| N1 dublet | Samme dato alene er ikke længere et kort (opgave 2). Og halvdelen mangler: kun Python søger, og `presens_kendte.sql` finder kun personer gennem **stamtavlens** poster, så en, som en tidligere liste oprettede, ville blive »ny« igen |
| N2 levende | Skærpes (B1). `insert_person_with_receipt` giver `levende=false, privat=false` og kan ikke stå alene |
| N4 barn | Orden og slægt til adoptivbørn er forkerte (B6, B8), og 7b's skrivere er lukket for tillæg (`tillaeg_operationer`: »aldrig«) |
| T6 frist | `import_vindue_vurder` tager **alle** familier, en ny person er medlem af. En rettelse af forældrenes gamle vielse ville lukke fortrydelsen |
| T7 »forbered nye personer på forhånd« | Forældet: kernen kræver udgivelsens bevisrække for enhver skrivning, så alt sker i den ene transaktion |
| T8 kildebundet bånd til forælder | Forældet: `relation.parent` er med vilje ikke i `tillaeg_praedikater` (B3) |

## Beslutninger

- **B1. Alle nye oprettes som levende og private, uden undtagelse.** Viser listen en død, skrives dødsdatoen som en oplysning, og personen kommer på arkets liste til redaktøren,
  som N7 gør for kendte. Så kan hverken en fejllæst dato eller et forkert dødstegn gøre en nulevende synlig. Prisen: en død ny bliver skjult, til redaktøren har klikket to gange
  (`red_set_levende`, `red_set_privat`), og klikket lukker tillæggets fortrydelse.
- **B2. Alt om en ny person står ét sted:** i godkendelsens kort (`creation_import_disposition`, art `identitet`, `person_id` NULL). De tre nye trin får en tom payload og læser
  kortet. Et id, der ikke findes, når arket laves, er `null` i pakken, og serveren slår det op.
- **B3. Båndet til forældrene er en medlemsrække, ikke en kildebunden påstand**, så bogen vises ikke som kilde på båndet. Beviset er kortet, kvitteringen og personaens post med sidetal.
  En påstand kan lægges oven på senere.
- **B4. Kun bånd til en ny.** Et kort hører altid til en ny person, så et bånd mellem to, vi har, kan ikke skrives (specens »kun kontrol«). Del A's kort `IKKE_ET_PAR` og
  `NYT_BAAND_TIL_KENDT` får kun svaret `kun_oplysning`. `FAMILIE_MED_EN_PARTNER` må svare `opret` **kun**, når listen ikke gør et af den enlige families kendte børn til barn af den nye.
- **B5. Dubletsøgningen findes i én udgave, i SQL.** Mennesket svarer »ikke samme« i arket, og kortet bærer en **kontrolsum af de stoppende kandidaters id'er og grunde** (`kun_dato` er ikke med, opgave 2). Serveren søger igen og kræver samme sum,
  så både en ny og en forsvunden kandidat stopper. Kandidaterne skal ikke i målet, for de røres ikke; kun familiens egne skal (forældre, partnere og søskende).
- **B6. Orden.** Et nyt barn får ingen `ordinal`, som i Redaktionen (`red_tilfoej_barn`), og står efter dem, der har stamtavlens nummer. En ny ægtefælle får bogens ægteskabsnummer på
  begge partnerrækker; er det taget hos den kendte, er det et kort. Kendte rækker omnummereres aldrig.
- **B7. Slægt og linje regnes af serveren** af faderens egne rækker: hans agnatiske slægt, og hans linje, hvis han har præcis én. Ellers ingen. Går båndet gennem moren, er det et kort, og barnet
  oprettes uden slægt (`docs/decisions.md`: børn af kvindelinjen er ikke omfattet).
- **B8. Første udgave opretter kun »barn« og ægtefælle.** Disse er kort og oprettes ikke: adoptiv-, pleje- og stedbørn (de hører ikke til slægten, projektejeren 12/12); en forælder, der kun er
  nævnt i en note, og barnet med, for et barn kræver begge forældre; forældre, der ikke var gift. De står på arkets liste over ikke oprettede, så redaktøren kan gøre det i hånden.
- **B9. Ventetiden på 14 dage beholdes, og en redaktør kan lukke den for én navngiven import** (opgave 8). Er en person oprettet af en anden import med åben frist, afviser kernen ham som mål
  (`TILLAEG_PERSON_I_ANDEN_IMPORT`). `red_luk_import_vindue` hjælper ikke: den registrerer kun en lukning, der allerede er sket. Lukningen sker aldrig af sig selv, og bagefter kan den import ikke fortrydes.
- **B10. `samme_som` skrives aldrig.** Er træffet en dublet, peger arket på gruppens hovedperson. Findes forældreparret kun gennem en dublet, er det et kort.

## Rækkefølge i en udgivelse

`godkendelse` → **`ny_person`** → `person` → `accept` → **`ny_familie`** → **`nyt_barn`** → `faktum` → `vielse`, derefter kernens aktivering, tælling og
afslutning uændret. De nye trin har kernens form. Nøglen er en personas nøgle: personens egen, for familien den nye ægtefælles, for båndet barnets. Fejl nævner kun koden og postnøglen.

De må kun skrive i: `ny_person` i `person`, `source_persona_identity` og dens hændelse; `ny_familie` i `family` og `family_member`; `nyt_barn` i `family_member`, `person_slaegt_membership` og `person_lineage_membership`.

Er begge ægtefæller nye, står ægteskabet på **ét** af de to kort. En ny med to ægteskaber i samme liste får det andet på den anden nye ægtefælles kort; er den anden kendt, er det et kort.

Fælles for opgave 1-9: blokken `tillaeg-nye-personer` i `schema.sql` og `db-migrations.sql`. **Kun funktioner:** nye i `private`, nye kroppe til kernens og én offentlig `red_`-funktion
(opgave 8). Ingen tabel, kolonne, CHECK, trigger eller indeks. Hver opgave retter også listerne i `db-rls.sql`/`db-verify.sql`, `tillaeg_koder.R` (genereres),
`tests/sql/tillaeg-laase-inventar.tsv` og, når et trin kommer til, `tests/sql/fixtures/bogtekst.sql`. Prøverne er nye grupper i `tests/sql/test-tillaeg-kerne.sql` med hver en linje i `ci.yml`.

**Kernen blev lagt i prod først og alene (§136).** Dens blok og kontrolsummerne på den ændres derfor ikke. En funktion, begge blokke har, står to gange i `schema.sql`; den i sektionen
`tillaeg-nye-personer` er sidst og gælder. Kernens enhed i `db-verify.sql` kender begge summer (`CASE WHEN to_regprocedure('private.tillaeg_ny(uuid,text)')`). `schema.sql`
uden sektionen skal have præcis prods funktioner, og `tools/tillaeg-kerne-ddl/synk.py` stopper, når prods udgave af en funktion er ændret, siden denne blok blev skrevet (`byggegrundlag-nye-personer.txt`).

## Opgaver

### 1. Godkendelsen kender nye personer (mellem)

**Bygger:** `tillaeg_trin_godkendelse` tager den valgfrie liste `nye`. Hvert element har præcis disse felter; et ukendt eller manglende felt afvises:

| Felt | Type og tilladte værdier |
|---|---|
| `persona_key` | tekst; en persona i importens egen kilde, højst én gang i `nye` og `personer` tilsammen |
| `koen` | `mand`, `kvinde` eller `ukendt` |
| `foraeldre` | `null` eller `{personer, family_id, slaegt_id, lineage_id}`: præcis to forskellige henvisninger; heltal eller `null` for de tre id'er. `family_id` er kun `null`, når mindst én af de to er i `nye`; så er det familien, denne import opretter. Er en af de to ny, **skal** den være `null`: en ny står ikke i en familie, vi har |
| `familie` | `null` eller `{med, ordinal, enlige}`: én henvisning; heltal fra 1 eller `null`; liste af familie-id'er, evt. tom (B4) |
| `kandidater_sha256` | 64 tegn hex; også den tomme liste har en sum, så »ingen kandidater« er et svar |

En henvisning er præcis én af `{"person_id":heltal}` og `{"persona_key":tekst}`, den sidste kun til en anden i `nye`. Kortet gemmes som `{"grundlag":"ny_person",…}`.
`private.tillaeg_ny(p_import_id uuid, p_persona_key text) RETURNS jsonb` læser det. `private.tillaeg_oploes(p_import_id uuid, p_henvisning jsonb) RETURNS bigint` giver id'et; en
ny kan kun findes gennem den accepterede identitet, som **denne** import har skrevet i **denne** transaktion; ellers `TILLAEG_NY_IKKE_OPRETTET`.

**Et tillæg med nye kan ikke udgives halvt:** `tillaeg_daekning` tæller hver ny som et hul (`ny_person`), til importen selv har skrevet personen, koblingen til hende og de medlemsrækker, hendes kort har
(`barn` for `foraeldre`, `partner` for `familie`, og mindst én, når ægteskabet kun står på den andens kort), og `red_import_skrevet` afviser med `IMPORT_SKREVET_DAEKNING_MANGLER`. Kvitteringen fra godkendelsen er uændret og tæller ikke de nye.

**Afviser:** `TILLAEG_NY_PAYLOAD_UGYLDIG`; `TILLAEG_NY_BOGTEKST` (importen læser ikke selv bogtekst ind); `TILLAEG_NY_BAAND_KENDTE` (to kendte forældre uden `family_id`: et bånd mellem kendte er redaktørens, B4); `TILLAEG_NY_LOES` (intet bånd fører til en i målet, heller ikke gennem andre
nye); `TILLAEG_UDEN_FOR_MAAL` (en kendt i `foraeldre` eller `familie` mangler i målet, kernens krav 11); `TILLAEG_PERSON_DOBBELT`.

**Prøver** (`nye_godkendelse`): `nye_form` (hvert felt, forkert og manglende); `nye_loes`; `nye_kendte_foraeldre_uden_familie`; `nye_krav11`; `nye_oploes_fremmed` (en persona, en anden import har koblet, er ikke ny);
`kendte_uaendret` (kernens egne grupper er grønne uden ændring).

### 2. Dubletsøgningen (stor), og målingen, der skal være bestået før opgave 10

**Bygger:** `private.tillaeg_ligner(p_import_id uuid, p_nye jsonb) RETURNS TABLE(persona_key text, person_id bigint, ny_persona_key text, grund text, stopper boolean)`. `p_nye` er
listen fra opgave 1 uden summerne, så arket kan spørge, før kortene findes. Ét kald søger for alle nye i **alle** personer: skjulte, kladder, andre slægter og andre importers, men ikke importens egne.

| Grund | Træf | Stopper |
|---|---|---|
| `dato_og_mere` | samme hele fødselsdato **og** et fælles navneled, en fælles forælder eller samme slægt | ja |
| `navn_og_aar` | samme fulde navn, og fødselsår højst to fra hinanden eller ukendt hos en af dem. Er det ukendt hos den, vi har, og døde hun før den nyes fødselsår, er det ikke et træf | ja |
| `soeskende` | barn af en af forældrene med samme første fornavn, **eller uden navn**, eller med et andet fælles fornavn, medmindre fødselsårene er kendt og mere end to fra hinanden | ja |
| `foraelder_og_aar` | en fælles forælder, og fødselsår højst to fra hinanden eller ukendt hos en af dem, uanset navnet. To kendte hele dage mere end 300 dage fra hinanden er søskende | ja |
| `partner` | anden partner til den kendte ægtefælle med et fælles navneled, **eller uden navn** | ja |
| `navn_delvist` | mindst to fælles navneled i vilkårlig orden, hvoraf ét ikke er et slægtsnavn, og fødselsår kendt hos begge og højst to fra hinanden; kun uden en stoppende grund | nej; vises i arket som `kun_dato` |
| `kun_dato` | samme hele fødselsdato og intet andet | nej; tælles og vises i arket |

De samme grunde gælder mod listens andre nye (`ny_persona_key`). En dublet i basen gives som gruppens hovedperson. En ny uden navneforslag stopper (`TILLAEG_NY_NAVNLOES`).
**Pladsholdere er ikke navne** (»(Datter)«, »(Søn)«, »(Dødfødt søn)«, »(Hustru)«, »(Mand)«, »(Ukendt)«, »Ukendt« alene, »N. N.«, »NN«, visningens pladsholdere): samme regel som `harRigtigtNavn` i `packages/feed/src/forside.ts`, her
`private.tillaeg_har_navn`; `tests/fixtures/navn-pladsholdere.json` prøver begge. En ny med kun en pladsholder stopper som navnløs.
Et samme kendt ægtefælle med et fælles navneled stopper allerede som `partner`, så `navn_delvist` har ingen regel for det.

**Hvorfor `kun_dato` ikke stopper:** to fremmede med samme fødselsdag bliver flere, jo flere slægter der kommer til, og et ark fuld af tomme kort bliver ikke læst. Risikoen er en person, vi har under et
**helt** andet navn. Er det et barn, fanger den fælles forælder det. Er det en, vi har som unavngiven hustru, fanger `partner` det. Tilbage er en ægtefælle, der findes et andet sted i basen uden ét
fælles navneled og uden fælles slægt. Hun står på arkets liste over `kun_dato` med begge navne, og sker fejlen alligevel, kan redaktøren koble de to med `samme_som`, uden at noget går tabt.

**Restrisiko efter kontrollen.** Uden et fælles bånd (forælder eller ægtefælle) og uden en fælles hel dag findes en person ikke, når navnet ikke er det samme i samme orden og
fødselsåret mangler hos en af dem (også ved et led mere eller byttet rækkefølge), eller når højst ét led er fælles (kaldenavn, nyt efternavn, trykfejl). Kun fødslen læses, ikke dåben
eller faktummet `tilnavn`, og »Fru N.N.« er et navn efter reglen i forside.ts. Med et fælles bånd er der også huller: samme forældre, ens lydende navn og
to forskellige hele datoer mere end 300 dage fra hinanden giver ikke træf, og samme ægtefælle med et helt andet navn heller ikke. Rå dødsdatoer læses ikke;
kun dødens grænser i basen bruges. Kendt rest, som ikke rettes: et nyt slægtsnavn,
der ligner et fornavn, kan ændre, hvad der tæller som fornavn, og dermed ændre træf og kontrolsum.

**Navne.** Basen har ingen brugbar foldning: `relation_fold_raw_text` samler kun delte ord. Ny `private.tillaeg_navneled(p_navn text) RETURNS text[]` med samme regler som `fold`, `navneled` og
`lydnoegle` i `presens_sammenlign.py`; de to udgaver holdes ens af én fælles fil med opdigtede eksempler, som begge prøver læser. **Hvor der læses:** navn i alle påstande på fakta `navn` og `fødenavn`, også
fravalgte, samt `person.visning_fuldt_navn`; fødsel i `date_min`/`date_max` på alle påstande på fakta `fødsel`, og er grænserne ikke en hel dag, også dagen i `date_raw` (også med »f.«/»*« foran eller et sted efter årstallet; usikre tillæg giver kun året). For den nye: hendes personas egne forslag. Forslagene bærer ingen
datogrænser (de rejser først med kortets faktum), så hendes dato læses af den rå tekst med den smalle læser `private.tillaeg_dato`: fuld dato (også »12. mai«, »Oct.« og komma før årstallet), ellers årstallene. Påstande, importen
selv har skrevet, holdes ude. **Indeks:** intet nyt.
`ix_fact_type_subjekt` finder de tre slags fakta, `ix_assertion_target` deres påstande; navne og datoer læses igennem én gang pr. kald. **Tid**, mens `change_set` er låst: højst 2 s for
200 nye mod en base af prods størrelse, og stadig kernens 30 s for hele udgivelsen. Holder det ikke, tages et indeks op som en egen beslutning.

**Læsningen af tabellen:** et »fælles fornavn« er et fælles navneled, der ikke er et slægtsnavn (`slaegt.navn`, `lineage.slaegtsnavn`); »samme fulde navn« er de samme led i samme orden;
`kun_dato` gives kun, når ingen anden grund rammer samme kandidat; tvillinger stopper som `dato_og_mere`, og et menneske svarer »ikke samme«. Kontrolsummen regnes af
`private.tillaeg_kandidat_summer(p_import_id, p_nye)` (én sum pr. ny over de stoppende kandidater, også den tomme liste), så arket og serveren regner den ens.

**Målingen køres** på en lokal kopi fra repo-roden: `psql -X -v ON_ERROR_STOP=1 -d <kopi> -v importer='<mønster>' -v ventet=114 -f tools/tillaeg-kerne-ddl/maal-dubletter.sql`. Udskriften er kun antal og tid, og sidste linje er BESTÅET eller IKKE BESTÅET: passer antallet af
søgte forskellige personer ikke, eller mangler en navneforslag, er den ikke bestået. `ventet` er mindst 1, og et mønster uden søgte personer er ikke bestået.
Målingen holder alle målte importers egne påstande ude (ikke kun den søgte imports). Det kræver skrivning på kopien i en transaktion, der altid rulles tilbage
og ikke kan gemmes; filen afviser alt andet end en lokal socket.
»N finder kun sig selv på foraelder_og_aar« er dem, der kun blev genkendt på forældre og fødselsår: deres navn er altså ikke prøvet, og tallet tæller ikke med
i BESTÅET. Det er en nedre grænse, for `dato_og_mere` kan også ramme uden navnet (fælles forælder eller slægt og samme dag).
En søgt person får kun sit forældrepar med, når familien har netop to partnere; med én kendt forælder prøves `soeskende` derfor ikke for ham.

**Betingelse før opgave 10:** søgningen køres på en frisk lokal kopi. Reventlows seks lister har ingen nye, så hver af deres personer søges, *som om* han var ny; svaret er kendt. De 114 er dem, vi allerede har genkendt, så målingen siger intet om dem, vi ikke genkendte. Krav:
**alle 114 finder sig selv med et stoppende træf**, og der er **højst ét stoppende træf på en anden for hver fem personer og højst 20 i én liste**. Antal pr. grund, `kun_dato` og tid skrives i
`status.md` uden navne. Er kravet ikke opfyldt, rettes grundene, og der måles igen, før arket bygges.

**Prøver** (`nye_dublet`): ét navngivet tilfælde pr. grund; `kun_dato_stopper_ikke`; `trykfejl_i_dato` (samme navn og forælder, forkert dag: træf); `skjult_og_kladde`; `alias_giver_hoved`;
`tvillinger`; `ingen_traef`; `uden_navn_stopper`; `navneled_ens_med_python`; `tid`; pladsholderne, den rå dato, `foraelder_og_aar`, `navn_delvist`, død før fødslen, mellemnavn i en
søskendeflok og importens egne påstande.

### 3. Trinnet `ny_person` (mellem; det farligste)

**Bygger:** `private.tillaeg_trin_ny_person` indsætter med `insert_person_with_receipt(true,NULL)` (som kladde) og sætter `levende=true`, `privat=true` og `koen` i den **næste** sætning.
Derefter identiteten med oprindelsen `person_create`. Navnet kommer i `faktum`-trinnet. Der skrives ingen `person_external_id`: listens nummer er ikke en plads i stamtavlen.

**Kernens krav 10** (søg igen, når personen skrives) opfyldes her: `godkendelse` kalder søgningen én gang for alle nye og sammenligner summerne, og `ny_person` afviser uden en sådan godkendelse i samme
transaktion. Det sker efter kernens låse, så ingen redaktør kan nå at gemme en person imellem: hver redaktørskrivning åbner et ændringssæt og venter på låsen på `change_set`. En import, der åbnes med
`begin_import_kerne`, venter på fortryd-låsen. **Kendt rest:** to ældre skrivere, `red_apply_reimport_person_create` og `red_apply_reimport_relation_person_create`, tager ingen af de to låse, så kørt
for en **anden** kilde i samme øjeblik kan de tilføje en person, søgningen ikke ser. Målt: selve indsættelsen
(`insert_person_with_receipt`) går igennem fra en anden forbindelse under de låse; hele den gamle import er ikke kørt. Kør derfor ingen anden import, mens et tillæg udgives. De gamle skrivere er ikke ændret.

**Afviser:** `TILLAEG_NY_DUBLET` (summen passer ikke), `TILLAEG_NY_FINDES` (personaen er koblet), `TILLAEG_PERSONA_FREMMED` (importen har ikke selv skrevet personaen; samme krav
som kernens persontrin, og godkendelsen stiller det ikke for de nye), `TILLAEG_NY_SYNLIG` (trinnet læser selv rækken igen til sidst; opgave 6 gentager det ved afslutningen) og
`TILLAEG_GODKENDELSE_FOERST`. `TILLAEG_NY_FINDES` gælder enhver afgørelse om personaen, også en afvist. Fejlen siger ikke, hvem der ligner; det viser arket med `tillaeg_ligner`.

**Prøver** (`nye_person`): `foedt_levende_privat` (skjult for gæst og medlem efter **hver** sætning og efter aktivering); `doed_i_listen_er_levende`; `gammel_levende` (født for 105 år siden);
`ny_persona_fremmed` (en persona, en anden import har skrevet, afvises); `dublet_efter_arket` (en person, der kom til efter arket, stopper); `kandidat_vaek` (en, der er forsvundet, stopper også); `kandidat_uden_for_maal` (godtages); `genafspilning` (samme element to gange
giver én person); `kvittering_uden_navn`.

### 4. Trinnet `ny_familie` (mellem)

**Bygger:** `private.tillaeg_trin_ny_familie`: én familie (`type='vielse'`) og to partnerrækker efter kortet. Kvitteringen bærer familiens id i feltet **`family_id`**, som allerede står i
`tillaeg_kvittering_ord`; ingen nye ord. `private.tillaeg_familie(p_import_id uuid, p_persona_key text) RETURNS bigint` læser det i kvitteringen fra samme kørsel.

**Afviser:** `TILLAEG_FAMILIE_FINDES` (de er et par i forvejen, også gennem en dublet), `TILLAEG_FAMILIE_ENLIG` (den kendte har en familie med børn og uden partner, som ikke står i `enlige`),
`TILLAEG_FAMILIE_NUMMER` (B6), `TILLAEG_NY_BAAND_UMULIGT` (de to har en fælles forælder, altså hel- eller halvsøskende, eller den ene er den andens forfader i et hvilket som helst led; eller det samme ægteskab står på begge parters kort), `TILLAEG_NY_BAAND_DUBLET`
(den kendte peger selv på en anden med `samme_som`, B10; gælder også forældre i `nyt_barn`). `_tjek_partner_loft` gælder uændret.

Som bygget: `enlige` skal være **præcis** den kendtes (og dens dubletters) familier med mindst ét barn og uden anden partner, hverken færre eller flere; en ny har ingen.
Nummeret må ikke stå på en partnerrække hos nogen af de to, heller ikke hos en ny, der gifter sig to gange.

Slægtskabet prøves af `private.tillaeg_beslaegtet`: en ny har de forældre, hendes kort nævner, en kendt dem, databasen har, og en dublet er samme person. Regnestykket slutter også, når de gamle data går i ring. Fætter/kusine og onkel/niece er tilladt. Sted- og plejeforhold tæller ikke (kun rollen `barn`).

**Prøver** (`nye_familie`): `kendt_og_ny`, `begge_nye`, `par_findes`, `par_gennem_dublet`, `enlig_familie`, `nummer_taget`, `kendte_raekker_uroert`, `ny_gift_med_egen_foraelder`, `samme_aegteskab_paa_begge_kort`, `ny_gift_med_kendt_soeskende`, `ny_gift_med_soeskende_gennem_dublet`, `to_nye_soeskende_gift`, `ny_gift_med_halvsoeskende`, `ny_gift_med_bedsteforaelder`, `ny_gift_med_faetter` (går igennem).

### 5. Trinnet `nyt_barn` (mellem)

**Bygger:** `private.tillaeg_trin_nyt_barn` skriver medlemsrækken med rollen `barn` og, efter B7, slægt og linje. Serveren regner selv og sammenligner med kortet. **Kernens krav 9** opfyldes her: alle familiens
øvrige børn skal stå i `p_maal.personer`, så et navnløst barn, som en redaktør imens har givet navn, ikke bliver oprettet igen.

**Afviser:** `TILLAEG_BARN_FAMILIE` (andre forældre end kortets, eller en kendt familie er uden for målet), `TILLAEG_BARN_SOESKENDE` (krav 9), `TILLAEG_BARN_SLAEGT`, `TILLAEG_NY_BAAND_UMULIGT` (to nye som hinandens forældre, eller en længere kæde i ring),
`TILLAEG_NY_BAAND_DUBLET` (B10), `TILLAEG_NY_IKKE_OPRETTET` (den nye far har forældre på kortet, men hans eget bånd er ikke skrevet endnu).

Som bygget, strengeste valg: familiens partnere er præcis kortets to id'er; `ugift union` og `partnerskab` afvises (B8); et barn, der allerede er barn et sted, afvises; krav 9 gælder alle
medlemmer, der ikke er partnere (også pleje-, sted- og adoptivbørn, skjulte og kladder). Far er den ene af de to med køn mand; er der to eller ingen, får barnet ingen slægt. Slægten er faderens
agnatiske, når han har præcis én; linjen kun, når han har præcis én linjerække i alt, som `member` eller `founder`, og den hører til slægten. **Programmet (opgave 11) skal sende `nyt_barn`
for forældre før deres børn.**

**Prøver** (`nye_barn`): `kendt_familie`, `ny_familie`, `forkert_aegteskab` (faderen har to, kortet siger det andet), `soeskende_uden_for_maal`, `soeskende_faar_navn_imens`, `slaegt_gennem_far`,
`gennem_mor_uden_slaegt`, `far_uden_slaegt`, `far_med_to_linjer`, `far_ny_i_samme_liste`, `nye_hinandens_foraeldre`, `nye_foraeldre_i_ring`.

### 6. Oplysninger på de nye, og afslutningen (stor)

**Bygger:** `faktum` og `vielse` tager `person_id: null` og `family_id: null`. Id'et slås op af forslagets **egen** persona, aldrig af payloaden, og `null` for en kendt afvises.
»Egen« nedenfor er en person eller familie, som denne import har indsat i denne kørsel, og som har et kort. Kernen afviser den i dag disse steder; undtagelsen gælder kun egne rækker:

| Sted i dag | Afviser fordi | Undtagelse |
|---|---|---|
| `tillaeg_person_ok`: `TILLAEG_PERSON_UKENDT` | personen er kladde | egen må være kladde |
| `tillaeg_person_ok`: `TILLAEG_UDEN_FOR_MAAL` | id'et kan ikke stå i målet | egen kræves ikke i målet |
| `faktum`: `TILLAEG_TITEL_KORT` | en ny øverste titel kræver et kort med `person_id` | egen: ingen titel at fortrænge |
| `faktum`: `TILLAEG_VISNING_AENDRET` | navn, fødsel, død og titel udfylder den tomme visning | **ingen**; pakken sætter altid `maa_aendre_visning` på de fire for en ny |
| `vielse`: familien i målet, og prøven af begge parter | id'et findes ikke, når målet laves | egen familie fra kvitteringen; begge parter prøves som ovenfor |
| `red_tillaeg_afslut`: faktums subjekt uden for målet | id'et er nyt | egen person og egen familie; sted og bopæl som før |
| `red_tillaeg_afslut`: `UPDATE` på `person` uden for målet | trin 3, aktiveringen (`staged`) og visningen retter rækken | egen person |
| `red_tillaeg_afslut`: påstandens faktum er ikke i målets fakta | samme grund som subjektet | faktum på egen person eller egen familie |
| `red_tillaeg_afslut`: visningen af kendte forældre | `tillaeg_floruit_personer` kender kun vielser | partnerne i en familie, der har fået en egen medlemsrække |

**Ingen** undtagelse: `tillaeg_person_kobling` (koblingen skrives kun af `ny_person`), tabellerne pr. trin (de står i `tillaeg_trin`; `tillaeg_daekning` kender også trinnene), og relationer og påstande på andet end fakta.

`red_tillaeg_afslut` får desuden tre krav: hver egen person har `levende=true` og `privat=true` (`TILLAEG_NY_SYNLIG`); hver har et navn i visningen og mindst én egen medlemsrække (`TILLAEG_NY_UFAERDIG`);
personer, familier og bånd er præcis dem, kortene kræver (`TILLAEG_NY_DAEKNING`). Intet nyt låsetrin.

**Rettet under bygningen:**
- `tillaeg_person_ok` er **ikke** ændret, for persontrinnet kalder den også. Undtagelsen står i `tillaeg_ny_person_ok`, som kun `faktum` og `vielse` bruger. Har tillægget et `grundlag`, afvises en ny
  (`TILLAEG_PERSON_FREMMED`): et grundlag er en liste over afdøde.
- `null` gælder kun, når forslagets egen persona (for en vielse: mindst én af de to) har et kort. Ellers er svaret som før (`…_PAYLOAD_UGYLDIG`). Et tal for en ny afvises altid.
- Ét sted, `tillaeg_nye_raekker`, regner de egne rækker ud af kortene. Alle undtagelser i afslutningen bruger det.
- `TILLAEG_NY_DAEKNING` sammenligner rækkerne én for én, ikke antal, både på skrivelisten og i tabellerne, og tager forbindelser (`relation`) med. En byttet række giver samme antal.
- `TILLAEG_NY_SYNLIG` gælder alle personer, importen nogensinde har indsat, for aktiveringen fjerner kladden på dem alle.
- De nyes visning skal være den, konklusionerne giver; det prøves som for de kendte (`TILLAEG_VISNING_AENDRET`).

**Tjekket af `levende` og `privat` (`TILLAEG_NY_SYNLIG`) SKAL komme i samme ændring som undtagelsen for egne personer i `TILLAEG_SKRIVNING_UVENTET`.**
I dag er det alene den generelle afvisning, der opdager, at en ny er gjort synlig mellem trinnet og aktiveringen. Kommer undtagelsen først, står døren åben.

Dækningen (`tillaeg_daekning`) kræver siden opgave 4/5, at kortets bånd stadig findes med den rolle og i den familie, kortet siger; den prøver ikke, om der er kommet
bånd til, som intet kort har. Det fanger `TILLAEG_NY_DAEKNING`.

**Til opgave 11 (målt i `gaest_og_medlem`):** en gæst kan se den nye families række (kun id og art) og den kendte ægtefælles egen medlemsrække, aldrig den nyes. Får et afdødt par et nyt barn, der er
nulevende, forsvinder **kilden** på parrets vielse for gæster og medlemmer (B0: den følger hele familien), og familiens årstal tæller ikke længere med i forældrenes viste årsspænd. Pakkens
`forventet_vaekst` skal derfor regne med flere rækker i `familier` og `medlemsraekker` og færre i `citationer`, alle under `andre`.

**Prøver** (`nye_udgivelse`): `hele_vejen` (kendt far, ny mor, to nye børn, vielse, dødsdato på den ene, alt i én import); ét navngivet tilfælde pr. undtagelse, hvor samme skrivning på en **fremmed** person
stadig afvises; `synlig_stopper` (en opdigtet fejl sætter `privat=false` før afslutningen: alt rulles tilbage); `fakta_paa_rette_person`; `null_for_kendt`; `ufaerdig`; `floruit_kendt_far` (kontrollens tilfælde: en dateret vielse, forældre uden fødsel og død, og et nyt barn gør deres viste virkeår tomt);
`gaest_og_medlem` (0 rækker om de nye i tællingens 12 slags **og** i de tre læsere, tællingen ikke kalder: `public_slaegt_personer` med `slaegter_uden_linje`,
`public_person_koordinater_for` kaldt med de nye id'er, og `public_haendelse_feed`).

### 7. Fortrydelse og frist (mellem)

**Bygger:** `tillaeg_fortryd_maal` tager familier med, hvor importen kun ejer en medlemsrække. Afslutningen springer ved `fortryd` visningen over for
de personer, som skrivelisten viser, at fortrydelsen selv har slettet; låsekaldet er uændret.
`import_vindue_vurder` ser, **kun for et tillæg**, på egne personer og egne rækker og ikke på resten af en kendt familie.
**Målt i opgave 3** (engangsbase, hvor afslutningens `TILLAEG_SKRIVNING_UVENTET` var slået fra): fortrydelsen stopper i `red_tillaeg_afslut` med `TILLAEG_VISNING_AENDRET`, også om en **kendt** ægtefælle.
Hun er kun i målet gennem den nye familie, og når den er slettet, mangler hun i billedet bagefter. Hun skal derfor stå i målets `personer`. Med begge steder slået fra slettede fortrydelsen personer,
koblinger, familie og medlemsrækker, og en genåbnet import gav igen én person pr. persona.

**Prøver** (`nye_fortryd`): `rundtur` (alle offentlige tabeller og visningsfelter er som før); `kilde_tilbage` (stamtavlens `relation-child-v1` er ugyldig efter udgivelsen og gælder igen efter
fortrydelsen); `frist_foraeldres_vielse` (rettelse af den gamle vielse lukker **ikke** fristen); `frist_nyt_barn` (rettelse af barnet gør); `bygget_paa` (har nogen givet den nye et barn eller en kilde,
stopper fortrydelsen og siger hvad); `genaabnet` (fortryd og udgiv igen giver én person).

**Rettet under bygningen:**
- Kun `tillaeg_fortryd_maal` og `import_vindue_vurder` er nye udgaver af kernens; resten står i `red_tillaeg_afslut`, som blokken i forvejen har. Fristen hører til en ældre blok end kernen
  (`import-l1b-rester`), så dens sum i den enhed har også to værdier.
- Kendte forældre, hvis årsspænd kommer igen, er tilladt: kun partnerne i en familie, hvor fortrydelsen slettede en medlemsrække, og kun til det, basen selv regner ud.
- Fristen har sit eget opslag for et tillæg. Det begynder i importens egne personer og egne familier. En ny påstand på et faktum, tillægget har skrevet hos en **kendt**, lukker ikke; ændres tillæggets
  egne rækker dér, lukker den. For almindelige importer er opslaget ord for ord det gamle.
- Kernen fandt i forvejen alt i `bygget_paa` (barn, ægtefælle, kilde, oplysning, note, billede, bogmærke, brugerens egen person, dublet, historie, forslag, feedkort, en anden persona). Der er kun
  kommet prøver til. Et bogmærke, en historie og et feedkort stopper fortrydelsen uden at lukke fristen: fjernes de, kan den gennemføres.
- **Kendt begrænsning:** et forslag stopper også fortrydelsen uden at lukke fristen, og redaktionen har i dag ingen vej til at fjerne et forslag. Det løses i en særskilt opgave. En redaktør kan stadig
  lukke fristen (opgave 8).
- Afslutningen tæller kun sletninger fra samme transaktion. Uden det krav ville en sletning fra en tidligere kørsel give lov til, at en kendts årsspænd ændres nu, uden at fortrydelsen er årsagen.
  Den nye værdi skal under alle omstændigheder være den, basen selv regner ud.
- `rundtur` sammenligner hver række i alle tabeller i `public` og `private`. Kun revisionen og importens egne kontroltabeller må være ændret. Bindingernes gyldighed er et svar og ikke en række, så den
  sammenlignes for sig.

### 8. En redaktør lukker fristen for én import (lille)

**Bygger:** `public.red_luk_import_vindue_nu(p_import_id uuid, p_import_key text, p_koersel integer) RETURNS jsonb` med samme låse i samme orden som `red_luk_import_vindue`, som forbliver uændret. Kun en **publiceret** import
med åben frist; grunden gemmes som `redaktoer_valg`, og en lukket gives uændret tilbage. Kaldes fra terminalen: `apply_reimport.R --luk-frist <importnøgle>` viser importens navn, udgivelsesdag og antal
oprettede personer med teksten »Importen kan derefter aldrig fortrydes. Fejl skal rettes person for person.« og kræver, at redaktøren skriver nøglen og en kode på fire cifre, der laves lige før spørgsmålet. Ingen anden kode kalder funktionen.

**Prøver** (`frist_lukkes`): `forkert_noegle`; `ikke_publiceret`; `fortryd_bagefter` (`VINDUE_LUKKET`); `naeste_liste_slipper_ind`; `andre_importer_uroert`; `forkert_koersel`; `to_gange`; `kun_redaktoer`; `aldrig_automatisk` (ingen andre kald i koden).

**Som bygget:** Er fristen allerede udløbet, eller er der rettet i importens rækker, uden at lukningen er registreret, gemmer funktionen den grund (`14_dage`, `fremmed_aendring`) og ikke
`redaktoer_valg`. »Importens navn« er kildens titel og udgave efterfulgt af importnøglen (importen har intet eget navn). Terminaldelen står i `luk_frist.R`. Verify-enheden
`tillaeg-nye-personer` tillader `authenticated` på netop denne funktion. Den anden halvdel af `aldrig_automatisk` (resten af repoet) står i `tests/testthat/test-luk-frist.R`.
Efter kontrollen: en anden kørsel end den viste (også ingen) afvises med `IMPORT_VINDUE_KOERSEL_AFVIGER`, også når fristen er lukket. `--luk-frist` kræver præcis ét af `--lokal-kopi` og
`--forventet-maal` og viser basens navn og vært; koden har intet flag og ingen miljøvariabel. SQL'en i `luk_frist.R` og terminalen prøves mod en rigtig base i
`tests/sql/test-luk-frist-terminal.sh`. Rækkelåsen og låsen på `change_set` prøves af låselistens negative prøve (`tillaeg-laase-inventar.py --fanger`).

### 9. »Slet helt« finder de nye, og id'erne på kendte i deres kort (stor)

**Bygger:** sletningens opslag (`tillaeg_kortkobling`, `bogtekst_personaer`) finder en ny person gennem identiteten, for kortets `person_id` er tomt.

**Id'er på kendte inde i kortet.** Et kort med grundlaget `ny_person` har kendte personers og familiers id i `vaerdi`: `foraeldre.personer[].person_id`, `foraeldre.family_id`,
`familie.med.person_id` og `familie.enlige[]`. Personsletningen ser i dag kun kolonnen `person_id`, og `person_purge_undtagelser` undtager `vaerdi` som »stabile kildenøgler og valg uden lokale id'er«.
Det passer ikke længere: slettes en kendt far helt, står hans id stadig på barnets kort. Derfor:

- »Slet helt« af en kendt person fjerner hans id fra alle kort, hvor han er forælder eller ægtefælle, i alle kørsler, også fortrudte. Slettes en familie med ham, fjernes dens id fra `family_id` og
  `enlige`. Kortet selv og bogens nøgler bliver stående. Id'erne på andre personer på samme kort røres ikke.
- Rækkerne står i sletningens plan og inventar som i dag (`L1b-disposition`, `nulstil`), så forhåndsvisningen tæller dem, og kontrollen efter sletningen finder et glemt id (`PURGE_REST`).
- Undtagelsens begrundelse rettes: `vaerdi` er ikke længere undtaget for disse felter. `slaegt_id` og `lineage_id` bliver; de peger på en slægt og en linje, ikke på en person.
- Et fjernet id skal kunne kendes fra et, der aldrig har været der: `family_id: null` betyder »importen opretter familien« (opgave 1). Kortet får derfor også et mærke, fx `"slettet": true`.
- Opslaget må ikke hvile på `grundlag` alene: dækningen af bogens tekst kan have overskrevet det ord. Felterne `foraeldre` og `familie` kendetegner kortet.
- Fortrydelsen af grundlagets import sletter også personer og nulstiller i dag kun kolonnen (`import_fortryd_slet_tabel`), og `TILLAEG_FORTRYD_FOERST` ser kun den. Begge skal kende de samme felter.
- Et tomt id må ikke stoppe noget: kortets id'er læses kun under selve udgivelsen. Fortrydelse, frist og genafspilning (opgave 3-7) bygger på skrivelisten og hændelserne, aldrig på kortet.
- Almindelig sletning (`person_slet_spaerring`) skal også kende en forælder eller ægtefælle, der kun står inde i et nyt kort; den ser i dag kun kolonnen `person_id`.
- En familie, der blev slettet, før dette blev bygget, kan have efterladt sit id i `family_id` og `enlige`. Opslaget skal tåle et id uden række og fjerne det sammen med de andre.
- Et bart id i importhistorikken må blive stående; kortets egne id'er skal væk. For `creation_import_write.pk` siger registret i forvejen »kun id'er«; for `reimport_event.payload` er
  det en afgørelse i denne plan.
- Det godkendte ark i `reimport_authorization` har de samme id'er. Det bevares ordret som i kernen (`S44a`), fordi dækningen prøver dets sum. Skal det ændres, er det en egen beslutning.

**Prøver** (`nye_slet`): `slet_ny_helt` (profil og bogtekst er væk, og fortrydelsen er lukket); `slet_kendt_med_ny_familie`; `slet_efter_fortrydelse` (teksten kan stadig findes og dækkes);
`slet_kendt_foraelder_paa_kort` (den anden forælders id bliver); `slet_kendt_aegtefaelle_paa_kort`; `slet_familie_paa_kort` (både `family_id` og `enlige`); `slet_kendt_paa_fortrudt_kort`;
`slet_kendt_efter_daekket_bogtekst`; `fortryd_grundlag_fjerner_id_paa_kort`; `almindelig_sletning_ser_kortet` (`person_slet_spaerring` for en forælder eller ægtefælle, der kun står
inde i et nyt kort); `gammelt_familie_id` (en familie slettet før tælles og fjernes uden fejl); `tomt_id_stopper_intet` (efter hver af de tre `…_paa_kort`-sletninger: genafspilning giver samme svar, fristen er uændret,
og tillægget kan fortrydes, hvis sletningen ikke selv har lukket fortrydelsen); `intet_id_tilbage` (id'et findes ikke i noget korts `vaerdi`).

**Rettet under bygningen:**
- `vaerdi` er taget helt ud af `person_purge_undtagelser` og står i `person_purge_inventar` ved siden af `person_id` (en kolonne kan ikke stå begge steder). `slaegt_id` og `lineage_id` på kortet bliver
  stående; de peger på en slægt og en linje. De andre slags kort har ingen lokale id'er i `vaerdi`.
- En ny person bliver i forvejen fundet gennem sin identitet, så længe den gælder. Det nye i `tillaeg_kortkobling` og `bogtekst_personaer` er tilfældet, hvor identiteten siden er **afvist eller flyttet**:
  importens egen hændelse siger, hvem kortet oprettede, og posten står på kontrollisten (`rettet_uden_binding`), som for en kendt.
- Mærket `"slettet": true` står på forælderen, ægtefællen eller `foraeldre`, hvor id'et stod. I `enlige` bliver id'et `null`. Dækkes kortet bagefter, bliver mærket `null`; feltet kan stadig kendes.
- En person eller familie kan kun slettes fire steder: `red_slet_person`, »Slet helt«, en imports fortrydelse og et fortrudt ændringssæt (`_version_delete_row`). Det sidste manglede her i planen. De tre
  sidste renser kortene; det første afviser en person på et kort (`PERSON_SLET_SPAERRET: import`). Der findes ingen almindelig sletning af en familie alene.
- `PURGE_REST: L1b-disposition` er en egen kontrol i »Slet helt«. Den almindelige kontrol bagefter ser kun rækker, der skulle slettes, ikke dem, der skulle nulstilles.
- To samtidige sletninger kan ikke vente på hinandens kort, og en godkendelse kan ikke skrive et id, mens personen slettes: låsekaldet før udgivelsen holder `daa-fortryd-slet` alene og kræver, at alle på
  kortet findes. `samtidig_med_udgivelse` prøver det med to forbindelser: sletningen kommer ikke til, mens kortet skrives, og bagefter gælder den gamle forhåndsvisning ikke
  (`PURGE_PREVIEW_AENDRET`).

**Hvad der bliver tilbage efter »Slet helt« af en ny** (prøven søger i hver tabel i `public` og `private`, også nye):

| Hvad | Hvor | Hvorfor |
|---|---|---|
| navn, datoer, bogens ord | ingen steder | dækket eller slettet |
| navnet i **en andens** post | kontrollisten i »Slet helt« | redaktøren vælger stedet eller svarer, at det bliver; linjen forsvinder kun ved en af delene |
| det bare id | `creation_import_write.pk` | importens skriveliste, kun id'er; ingen klient kan læse den |
| det bare id | `reimport_event.payload` | trinnets kvittering, kun id'er; en genafspilning svarer med den |

For en kendt på et kort står id'et også i det godkendte ark (`reimport_authorization.authorized_elements`), som bevares ordret (se ovenfor).

**Når en ny slettes helt, mens fristen er åben:** fristen lukker med det samme (`bogtekst_daekket`) og kan ikke åbnes igen, så **hele** importen kan ikke længere fortrydes. De andre nye mister intet; de
rettes eller slettes én for én. Var importen fortrudt i forvejen, findes personen ikke: teksten findes under »poster uden profil« og dækkes dér, også i fortrydelsens kopi.
**En senere liste med samme navn foreslår personen som ny igen**, for sletningen gemmer intet, der kan genkende vedkommende. Det er meningen; et menneske skal sige nej på arket (opgave 10).
At en **kendt** fjernes fra et kort, ændrer hverken frist, fortrydelse eller genafspilning. Har den kendte selv tekst i listen, lukker dækningen af den fristen, som i kernen.

**Tid** (kopi med 20.000 almindelige kort): uden nye kort er forhåndsvisning, svar og antal rækker bagefter ens for alle 31 personer i prøvebasen, men opslaget læser alle kort og koster ca. 2 ms (blokken må kun have funktioner, så der er intet indeks). Med 1.000 nye kort koster det
ca. 25 ms, og en person, der står på alle 1.000, vises på 0,2 s og slettes på 0,3 s.

### 10. Fra listen til arket (stor; først når målingen i opgave 2 er bestået)

**Filer:** `presens_kendte.sql`, `presens_forslag.py`, `presens_tillaeg.py`, `presens_kernark.py` og deres prøver. De nye kort og opslag ligger i `presens_nye.py` og `presens_nye.sql` under `.claude/skills/daa-presens/scripts/`.

**Som bygget:** Forslagsplanen har allerede poster for ukoblede personer og navngivne ægtefæller. Første manifest kontrollerer antallet. Ved tidligere lister bruger `noder --tidligere --sammenligning` også deres poster, og `presens_kendte.sql` får et kort over udgaver og kilde-id'er.
Arket tager eksporten med `--nye`. `ark --soeg` skriver kort uden summer, og `presens_nye.sql` giver træf og summer. Efter svarene køres begge igen med den endelige liste. `ark --til-maaling` giver det foreløbige ark. Den målte virkning skal vises i det nye ark og godkendes med nye svar.
Kernen kræver søskende i målet. Opslaget udvider målet med de eksisterende børn i de berørte familier og regner tilstanden igen. Et familievalg mellem flere ægteskaber gives med `--valg`, og et ja til en kandidat giver en ny personerfil med `ark --kobl`.

- `presens_kendte.sql` slår også op i tidligere præsenslisters poster og personaer; ellers bliver liste 1's nye barn »nyt« igen i liste 2.
- Nye personer skal med i listens **første** forslagskørsel: en post får kun forslag én gang. En ægtefælle uden egen post har allerede en persona (`…/v1`).
- `presens_tillaeg.py` får svarene i B4 og B8 og familienøgler efter den nye person (i dag `…/f`, som `tillaeg_element_led` afviser).
- `presens_kernark.py` skriver kortet fra opgave 1 med bogens ord ved siden af databasens personer. Arket har egne lister over: nye personer; kandidater med svar; `kun_dato`; ikke oprettede (B8);
  døde (N7 og B1); familier, der lukkes for gæster, og kilder, der falder væk (N6).
- Arket viser valget, når de to forældre har mere end ét ægteskab med hinanden; serveren tager den familie, kortet nævner.
- Arket siger, når et barn oprettes uden slægt, og hvorfor: det går gennem moren, en forælders køn er ukendt, faderen står i flere slægter, eller slægten står kun på en dublet af ham.
- **Arket viser hver vielses dato og ægtefællens navn på samme linje.** Har en ny to ægteskaber, kan serveren ikke se, om beviserne er byttet om: datoerne lander så på den forkerte ægtefælle, uden at
  noget stopper (genskabt i kontrollen af opgave 6). Kun et menneske med begge dele foran sig kan se det.
- Er en person slettet helt efter en tidligere liste, kommer vedkommende igen som ny. Basen kan ikke vide det, så arket skal sige det generelt, og redaktøren skal kunne svare »opret ikke« (B8).
- Det er arket alene, der holder adoptiv-, pleje- og stedbørn ude (serveren kan ikke se det), så det har sine egne prøver.

**Prøver:** `test_kendt_fra_tidligere_liste`, `test_ny_til_ark`, `test_kandidat_uden_svar_er_kort`, `test_kun_dato_vises`, `test_kun_oplysning_mellem_kendte`, `test_familienoegle_har_gyldig_form`,
`test_note_foraelder_oprettes_ikke`, `test_adoptivbarn_oprettes_ikke`, `test_doed_kommer_paa_listen`, `test_ark_uden_svar_kan_ikke_godkendes`, `test_to_aegteskaber_mellem_samme_par_er_et_valg`, `test_barn_uden_slaegt_siger_hvorfor`, `test_plejebarn_og_stedbarn_oprettes_ikke`,
`test_vielse_viser_dato_og_aegtefaelle_sammen`.

### 11. Pakken og tællingen (mellem)

**Filer:** `build_import_manifest.py`, `tillaeg_pakke.py`, `apply_tillaeg.R`, `tillaeg_taelling.sql`, `import-kontrol/tillaeg-noegler.json`.

- Arkets form tager `nye`, og `null` som id kun for en, der står i `nye`.
- **To slags tal, holdt adskilt.** Væksten fra oplysninger og vielser **regnes** af arket som i dag. Virkningen af de nye bånd (en kendt familie lukkes med sine kilder og billeder; en synlig død får en medlemsrække
  mere) **måles** i en prøvekørsel. Det er en undtagelse, kun for de nye bånd, fra kernens regel om, at `forventet_vaekst` aldrig regnes af målingen. Prøvekørslen (`--maal-virkning`, kun med `--lokal-kopi`) rulles altid tilbage. Arket bærer de målte tal, familie for familie; fortrydelsens måles på samme måde efter udgivelsen på kopien.
- **Det er ikke en cirkel**, fordi målingen kun må indeholde det, kortene forklarer: et fald i en kendt familie, der får et nyt medlem, eller i en ny familie familien selv og den kendte partners række (medlemsrækken og de to samlede læseres
  rækker om den). Alt andet stopper
  (`TILLAEG_VIRKNING_UFORKLARET`). **De nyes egen vækst er fast 0** og hentes aldrig fra målingen; den prøves for sig med de nyes id'er før gemning. Et menneske ser tallene, før arket godkendes, de er med i
  arkets sum, og kørslen i prod skal ramme dem præcist. De ændrer ikke, hvad der skrives; det færdige ark prøvekøres derfor én gang til.

**Som bygget (opgave 11):** de nyes vækst prøves i `tillaeg_nye_synlige.sql`, før `red_tillaeg_afslut`. Alt, gæster og medlemmer kan læse, er med eller står med en grund i prøven `nye_laeseveje`; en ny
læsevej uden stillingtagen gør den rød. Kontrollen ser id'er, ikke navne, for en ny kan hedde det samme som en kendt. Fortrydelsens tal er udgivelsens spejlvendt, fordi fortrydelsen tæller uden de
personer og familier, importen selv har oprettet; ellers ville en død familie med et nyt barn tælle som nulevende, og en ny familie med en kendt, der lever, skifte gruppe, så fortrydelsen stoppede. `--maal-virkning --fortryd` og `build_import_manifest.py --virkning <fil>` findes til tilfældet, hvor
basen har ændret sig siden udgivelsen.

**Prøver** (`test_tillaeg_pakke.py`, `test-tillaeg-program.sh`): `test_null_kun_for_ny`, `test_raekkefoelge`, `test_virkning_familie_lukkes`, `test_virkning_uforklaret_stopper` (en ekstra synlig række fra en opdigtet fejl kan
ikke måles ind), `test_ny_synlig_stopper_trods_maaling`, `test_fortryd_aabner_familien_igen`; i programmet: et ændret tal i arket ruller tilbage, og `--maal-virkning` uden `--lokal-kopi` afvises;
`to_aegteskaber_rette_dato`: en ny med to ægteskaber, hvor hver dato efter udgivelsen slås op på den rigtige ægtefælle **ved navn**. Pakken vælger beviset, og serveren kan ikke se en ombytning, så prøven skal
blive rød, når de to beviser byttes.

### 12. Hele vejen, opgradering og prod (mellem)

**Bygger:** `test-tillaeg-ende-til-ende.sh` får en opdigtet slægt med to lister: liste 1 opretter en ægtefælle og to børn; liste 2 opdaterer dem og opretter et til.
`test-tillaeg-nye-personer-upgrade.sh` kører blokken to gange oven på prods SQL. Prod-værktøjet er `tools/tillaeg-kerne-ddl/koer-blok.zsh`; en fortryd-fil lægger kernens gamle kroppe tilbage (også de ti
sletningsfunktioner fra opgave 9, hvoraf `person_slet_spaerring`, `person_purge_inventar`, `_version_delete_row` og `red_slet_person_helt` er ældre end kernen; siden 31/12 også
`person_purge_historik`, `person_purge_kontrol`, `bogtekst_kontrol` og `bogtekst_preview_fra_plan`, mens `person_purge_vielser`, `person_purge_navnesoegning` og `person_purge_naevner` er nye og fjernes) og afviser, når et tillæg
har oprettet en person. Derefter runbook, `status.md`, `teknisk-maalarkitektur.md`, og beslutningerne i `docs/decisions.md` mærkes som bygget.

**Prøver:** `to_lister`, i denne orden: liste 2 afvises (`TILLAEG_PERSON_I_ANDEN_IMPORT`); en redaktør lukker fristen for liste 1; liste 2 udgives; liste 2 fortrydes; liste 1 afvises med `VINDUE_LUKKET`.
`liste1_alene` (liste 1 kan fortrydes, så længe fristen er åben). `liste2_foer_liste1_udgivet` (stopper som dublet, når liste 1 er udgivet imellem). `upgrade_to_gange`, `fortryd_ddl`.
`redaktoer_foerst` (har en redaktør gemt samme barn, stopper importen). Det modsatte lover vi ikke: kom importen først, kan redaktøren bagefter oprette barnet igen, for `red_opret_person` og
`red_tilfoej_barn` søger ikke efter dubletter. Sådan er det for alle personer i dag.

**Som bygget (opgave 12, databasedelen):** kernen kommer i prod først, og blokken er sin egen ændring bagefter: 27 nye og 24 erstattede funktioner. `koer-blok.zsh tillaeg-nye-personer` kan det samme
som for kernen, med egen før-kontrol, efterkontrol og tilbagerulning; `synk.py` skriver filerne og holder dem ens med blokken. Runbookens afsnit 8 har forløbet og koderne.

- Tilbagerulningen afviser ikke kun, når et tillæg **har** en ny person, men når et tillæg nogensinde har haft en, også hvis det er fortrudt, eller personen er slettet helt. Kernens funktioner kender
  ikke sporene. Den afviser også ved en åben import, og når en af de 51 funktioner er ændret senere. Tillæg med kun kendte hindrer den ikke; kernen kan fortryde dem bagefter.
- Kernen kan ikke rulles tilbage, mens blokken ligger på (`TK_FORTRYD_DRIFT`).
- `test-tillaeg-nye-personer-upgrade.sh` prøver blokken og tilbagerulningen på prods SQL (31/12: §137; før det trin 3c og 3d i `test-tillaeg-kerne-upgrade.sh`), og `tools/tillaeg-kerne-ddl/proev-lokalt-nye.sh` prøver kørescriptet fra ende til anden.
- **Slægtsnavnene (§137):** et nyt barn får straks det arvede navn, og de viste navne på kendte ændres ikke. `person_purge_navnesoegning` kender nu også barnets eget registrerede
  slægtsnavn, når det afgøres, om forældrenes vielse kan blive (`vielse_barn` i `test-person-purge.sql`; `nye_udgivelse`, `nye_fortryd` og `nye_slet` i `test-tillaeg-kerne.sql`).
- **Ikke prøvet:** en rigtig kopi af prod. Det gør generalprøven før udrulningen.

## Hvad rammer prod?

- **DDL:** én blok, kun funktioner, efter `tillaeg-kerne`. Ingen data røres. Generalprøve på frisk kopi, sikkerhedskopi og »én ændring ad gangen« som ellers.
- **Data:** intet før den første liste med nye personer, som kræver sit eget ja. Reventlows 114 personer findes alle, så deres seks lister kan importeres **før** denne plan er bygget.
- **Apper:** ingen ændring. mobil: ikke relevant, fordi de nye personer kun ses af redaktionen.

## De fem fejl, der mest sandsynligt sker

| Fejl | Fanges af |
|---|---|
| En ny får tabellens standard (`levende` og `privat` falsk), eller en senere sætning nulstiller den, så en nulevende kan ses | `foedt_levende_privat`, `synlig_stopper`, `gaest_og_medlem`; i drift `TILLAEG_NY_SYNLIG` og den faste 0 |
| Et `null`-id slås forkert op, og en nulevendes fødselsdag lander på en synlig død | `fakta_paa_rette_person`, `null_for_kendt`; den regnede vækst, som ikke måles |
| Personen findes i forvejen: under et andet navn, uden navn, som skjult eller fra forrige liste | `nye_dublet`, `soeskende_faar_navn_imens`, `test_kendt_fra_tidligere_liste`; ved `kun_dato` kun et menneske |
| Barnet lægges i faderens forkerte ægteskab | `forkert_aegteskab`, `enlig_familie`; ellers kun et menneske, så kortet viser begge ægteskaber. Et umuligt ægteskab (søskende, forfader) afvises af serveren: `ny_gift_med_kendt_soeskende`, `to_nye_soeskende_gift`, `ny_gift_med_bedsteforaelder` |
| En undtagelse i afslutningen rammer mere end egne rækker | prøven pr. undtagelse i opgave 6 og `kendte_uaendret` |

## Ikke efterprøvet

- Da planen blev skrevet, var intet kørt; alt om koden var læst.
- Opgave 6 har vist, at vielsens binding gælder på en familie, importen selv har lavet, at kernens kontrolsum tåler en ny medlemsrække i en kendt familie, og at aktiveringen tager personer uden
  biografi, placering og `person_external_id`. Opgave 7 har vist, at en genåbnet import kobler samme persona igen, og at intet af første udgivelses id'er er tilbage
  uden for revisionen.
- Om grænsen på ét fremmed træf for hver fem personer holder. Tallet er valgt, ikke målt; målingen i opgave 2 afgør det.
- Hvor mange af de 41 børn i specens afsnit 8, der har en forælder kun i en note og derfor ikke oprettes (B8). Tælles, når opgave 10 begynder.
