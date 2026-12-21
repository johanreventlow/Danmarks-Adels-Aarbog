# Trin 7b — én samlet importvej for nye slægter

**Dato:** 2026-12-01, rettet 2026-12-02 efter byggertjek, Codex-review runde 1-3 (NO-GO → GO) og Fables designreview
(godkend med ændringer) · **Status:** udkast til projektejerens godkendelse · **Grundlag:** decisions 2026-12-01
pkt. 1-12, [forundersøgelsen](../../evidensbaseret-genimport/7b-forundersoegelse/README.md) med bilag A-D,
projektejerens valg i brainstormingen 2026-12-01/02 (§5).

**Reviewbudget (roadmapkrav 7), loft pr. leverance** (projektejeren 2026-12-02 efter Fables forslag; erstatter
decisions 2026-12-01 pkt. 11's »intet fast loft«):
- pr. leverance: én Codex-runde på planen og én på diffen, Opus afvejer;
- én ekstra runde kun ved et HØJ-fund;
- Fable kun på de DDL-tunge leverancer (L0, L1b) og aldrig inde i en dynamisk workflow.

Overskridelse kræver én linje i decisions (B13). Spec'en selv har brugt byggertjek, tre Codex-runder, Opus-dom og ét
Fable-review.

| Roadmapkrav | Svar |
|---|---|
| 1. Roadmapmål | Trin 7b, første nye slægt (roadmap »Aktivt programmål«). |
| 2. Led i værdikæden | Opret-benet (promotion → kanonisk oprettelse) og publicering for en slægt uden bestand; desuden kilde, segmentering, placement og identitet for nye records. |
| 3. Generel / profil / legacy | **Generel** vej + **profiler** (udgave/slægt som data). Ingen legacy-afvikling; de frosne loadere bruges ikke. |
| 4. Værdi | Læseren kan slå personer fra de tre slægter op med kildehenvisning og finde dem i slægtskabssøgningen. Redaktionen får én gentagelig importvej. |
| 5. Færdigbevis | §10. |
| 6. Erstatter | `load_daa.R`, `post_load_fixup.R`, `backfill_slaegtled.R` som oprettelsesvej; runderne E6, E7, E8, E9, E12, E15 og K9 som efterfølgende oprydning; de 1939-v50-navngivne manifestbyggere (§9). |
| 7. Reviewbudget | Se linjen ovenfor. |

---

## 0. Kort fortalt

Walstorp, Muggele og Revenfeld kommer ind som tre nye slægter gennem den samme kæde, som Reventlow blev bundet til bagefter. Alt,
Reventlow har på sin personside, skal de også have, og det skal være rigtigt fra start. Vi bygger vejen i trin og
prøver hvert trin på en frisk kopi af prod. Først når hele vejen er grøn på kopien, skrives slægterne til prod. De
skrives skjult og bliver publiceret samlet. Projektejeren ser kun kort, hvor maskinen er i tvivl, og gennemser til sidst
hele slægten på én side. Går noget galt, kan hele importen fortrydes med én handling. Bogens spor bliver stående, så
en ny kørsel kan bygge videre.

## 1. Formål og hvorfor

- **Bevis, at metoden kan klare en ny slægt** (projektejerens ord, decisions 2026-12-01). Hidtil er ingen af Reventlows
  personer, familier, fakta, embeder, godser eller narrativer oprettet af evidenskæden. De kom fra den frosne loader, og
  kæden har bagefter *bundet* dem (bilag A, hovedfund 1).
- **Én vej i stedet for 27 runder.** Reventlow fik sine data i separate omgange, hvoraf flere rettede loaderens fejl
  (titel i navnet, godser, datoer, køn for ingifte, henvisningsposter). En ny slægt skal ikke gennem det igen. Reglerne
  fra de runder bygges ind i oprettelsen.
- **Næste slægt skal være billigere.** Vejen skal være data (profiler) og generelle operationer. Den må ikke være kode,
  der nævner Walstorp, Muggele eller 2018-20 (decisions pkt. 4, vision, målarkitektur).

## 2. Mål, ikke-mål og anti-mål

**Mål**

1. De 101 personposter i s. 370–384 og 404–412 skal hver føre til en oprettelse eller en udtrykkelig disposition.
   De omfatter 93 nummererede og otte unummererede poster (§5.5). Forløbet omfatter også hver ægtefælle i et »Gift med«.
2. Fuld paritet med Reventlows kategorier (decisions pkt. 10): navn, tilnavn, titel, fødenavn, fødsel, død, dåb,
   begravelse, dødsårsag, ægteskaber (inkl. skilsmisse og ægteskabsnummer), forældre og børn, køn, embeder og erhverv,
   dekorationer, adling, klosterindgang, floruit, godser og steder, linje, slægtled og nummer, adelsnavn, narrativ,
   henvisninger, hændelser og billeder. **Generisk model** (projektejeren 2026-12-02):
   - Mekanismen dækker alle former: faktum på person, faktum på familie og relation til en opslagspost.
   - Alle kendte kategorier får en promotionsregel som data.
   - Kategorier, der forekommer i s. 370-384, bliver `integreret ende-til-ende`.
   - Resten prøves på opdigtede data og mærkes `isoleret implementeret`, indtil en slægt har dem. Forekomsten måles i
     S3.
3. Én fortrydelse af hele importen (§6.2), mens importen er skjult eller inden for vinduet efter publicering (§5.6).
4. Appen viser hver slægt for sig: slægtsliste, personside, forside, register og startkæde (bilag D).
5. Vejen kan køres igen for en ny slægt alene med nye profiler, vokabular og menneskets afgørelser.

**Ikke-mål**

- Levende personer, samtykke og præsenslister (`/daa-presens`). Projektejeren har fastslået, at personerne i de tre
  slægtsafsnit er døde (decisions 2026-12-04 og 2026-12-05).
- »En tredje årbog uden nye permanente overflader« (decisions pkt. 5).
- Fælles oprindelse med Reventlow som data. Den beskrives kun i tekst (decisions pkt. 7).
- De 97 Reventlow-ægtefæller uden persona (#424) og 1939's 16 `[NY]` (anden prøve, decisions pkt. 8).
- At rette tryk-afvigelserne i Reventlow-delen (s. 97 »VI nr. 9«, s. 122 »VIII nr. 21«). De registreres (§6.3 S10).
- Geo-berigelse (E13).

**Anti-mål** (det ville være en fiasko, selv hvis det teknisk virker)

- Reventlows eksisterende rækker ændres. Importen ændrer og sletter kun rækker, den selv har indsat (§6.2 regel 1).
  Nye rækker må pege på eksisterende, fx en Reventlow som partner i en ny vielsesfamilie.
- En ny loader i forklædning, dvs. direkte INSERTs uden om writerne, autorisationen og skrivelisten.
- Permanente overflader (funktioner, tabeller, scripts, CI-jobs) med slægts- eller udgavenavn.
- Persondata (personer, fakta, familiemedlemmer, narrativer) eller noget i appen bliver synligt for læsere før den
  samlede publicering. Strukturrækkerne (slægt, linjer, skema, nye godser, steder og organisationer, tomme familier)
  kan læses via API'et fra prod-skrivningen. `db-rls.sql` giver dem `USING (true)`, og `entitet_offentlig` gør deres
  fakta offentlige. **Mit valg:** det accepteres, fordi vinduet er kort (publiceringen følger samme dag, §6.5 L5), og
  fordi rækkerne ikke afslører mere end den trykte bog. Nye RLS-gates bygges ikke.
- Ukendte godsnavne oprettes automatisk, så #471's 179 dubletter gentager sig.
- En fortrydelse, der efterlader halve personer, som `red_reverse_reimport` gør i dag (bilag B §3.2).

## 3. Bindende rammer

- **Datamodellens invarianter 1-9** (CLAUDE.md). Det gælder især uforanderlige påstande med én konklusion ovenpå,
  cachen som envejs-projektion, fuzzy datoer med rå tekst og GDPR via `person.levende`.
- **Målarkitekturens gates**, især gate 7 (publicering) og gate 8 (apply/reversal: præcis den godkendte mængde, eget
  write-set eller restore). Nye kanoniske mål oprettes kun gennem identitets- og promotiongaterne, aldrig via
  Redaktionens `red_opret_*` (`teknisk-maalarkitektur.md:199-200`).
- **De frosne loadere** røres ikke (decisions 2026-10-27 B5).
- **Decisions 2026-12-01 pkt. 7-12:**
  - to selvstændige `slaegt`;
  - VI, VII og VIII bevares som kilde 1's koder;
  - ny rendition r2 på kilde 1;
  - ingen parallelle DB-spor i 7b's ceremonivinduer (pkt. 9, justeret 2026-12-02, §6.5);
  - dump med ekstern `age`-kopi og generalprøve før hver prod-skrivning.
- **Anon-fladen** (CLAUDE.md, »Robotter og misbrug«):
  - nye anon-grants skal begrundes i decisions;
  - nye klientkaldbare funktioner skal på c1-listen;
  - RLS verificeres som anon;
  - læsertid måles mod anons 3 s.
- **Paritetsreglen:** PR'er, der rører web, packages eller databasen, skal have en »mobil:«-linje.

## 4. Grundlag (målinger)

Forundersøgelsen står i bilag A-D. Under brainstormingen 2026-12-01 blev følgende målt eller efterprøvet i prod (kun
SELECT) og i koden.

1. **Persona-writerne for hovedposter forudsætter en person.**
   - `write_publication_persona` kræver `person_id` og en publiceret narrativbinding (`schema.sql:20306ff`).
   - `write_record_persona` kræver en eksisterende målperson (`:20505-20509`).
   - Kun `red_apply_reimport_person_create` (`:4258`) laver person, persona, persona-placement og identitet i ét
     greb. Den kræver en forudgående, accepteret record-placement (`:4268-4271`), men ingen person.
2. **Ægtefælle-personas kræver hovedpersonens accepterede identitet** (`relation_persona_input`, `principal_ok`,
   `:19950ff`), men ikke ægtefællen selv.
3. **Kilde 1's personas:** én pr. hovedpost (`<linje>-<nr>`) og én pr. ægteskabsfortolkning
   (`<post>#rel-marriage-…`). Børn har ingen egne personas; de er hovedpersoner på deres egen post.
4. **Personer bundet til kilde 1:**
   - 580 via kun hovedpersona;
   - 7 via både hoved- og relationspersona;
   - 234 via kun relationspersona;
   - 4 med eksternt id, men uden persona.
   - **97 partnere** i familier med en kilde 1-person har fakta, der citerer kilde 1, men ingen persona, identitet
     eller eksternt id. Loaderen lavede dem, og kæden har aldrig bundet dem. Noteret i #424.
5. **Redaktionens fortryd dækker ikke evidenslaget.**
   - `version_pk_registry` har 31 tabeller. Ingen af dem er `private.*` (personas, identiteter, placements,
     `reimport_event`).
   - `red_fortryd_change_set` afviser publicerede narrativer (`NARRATIVE_RECORD_DEDICATED_REVERSAL_REQUIRED`,
     `:10887`).
   - Det er derfor ikke en mulig fortrydelse af en hel import (§5.2).
6. **Slægtsnavn:** Reventlows rod-`lineage` har `slaegtsnavn = 'Reventlow'` (uden partikel). Linjerne IV og V har et
   `adelsnavn`-faktum. `slaegt.status` tillader `active`, `inactive` og `historical`.

## 5. Tilgange og valg

### 5.1 Forløbet persona → identitet → oprettelse (G6)

*Rettet efter Codex-review 2026-12-02 (fund 2). Første udkast valgte »placement → `person_create`« og stod i stå i
S3.* Fortolkningens forslagswriter finder hovedpersonens persona gennem helpostens primære mention og afviser hovedpersonens
claims uden den (`schema.sql:5311-5315`, `:5348`). Personaen skal altså findes **før** fortolkningen. 1939 gjorde
netop det: 6b lavede 555 personas uden identitet, runneren kørte (6c-1), og identiteten kom bagefter
(`ny-udgave-erfaringer.md` 6b »Erfaring«). Det er også målarkitekturens gaterækkefølge.

- **Valgt (hovedsessionens valg):** persona → fortolkning → placement → identitet og oprettelse.
  - Et persona-trin (S2b) giver hver helpost en persona uden identitet, bundet til helpostens **eksisterende**
    primære mention fra S1.
  - `person_create` får en gren, der genbruger personaen, dens mention og persona-placement i stedet for at indsætte
    dem (S5). Den samme gren gør genkørsel efter en fortrydelse mulig (§6.2).
  - Ægtefæller: relationspersona → identitet → oprettelse som før.
- **Fravalgt: placement og `person_create` før fortolkningen.** Det kræver ingen ny persona-writer, men skriver
  kanoniske personer og identitet før fortolkningsgaten. Dødsgrundlaget (G14) kunne så kun bygge på løse årstal.
- **Fravalgt: »opret alle personer først, bind bagefter«.** Det er loaderens model, og den bryder gate-rækkefølgen.

### 5.2 Fortrydelse (G13): projektejerens valg

| Mulighed | Hvad den betyder | Valgt? |
|---|---|---|
| Fortryd pr. trin, mens slægten er skjult | Hver skrivning fører sin skriveliste; trin fortrydes i omvendt rækkefølge | nej |
| **Fortryd hele importen** | Samme skriveliste, men kun én handling: alt for importen fjernes. En fejl i et sent trin betyder, at hele vejen skrives forfra | **ja** (projektejeren 2026-12-01) |
| Kun restore | Ingen ny kode, men vinduet lukker efter hver ceremoni | nej (forbliver sikkerhedsnet, pkt. 12) |

Forundersøgelsens forslag om at fortryde med `change_set` er forladt, fordi den mekanisme ikke når evidenslaget (§4
pkt. 5).

### 5.3 Menneskets rolle: projektejerens valg

**Valgt:** kort kun der, hvor maskinen er i tvivl, plus ét samlet gennemsyn af hele slægten før publicering.

Fravalgt:
- kort på alt, der skaber noget nyt (for mange kort, og det gentages pr. slægt);
- ingen kort (tvivlstilfælde om ægtefæller og godser ses først til sidst).

### 5.4 Vejen til prod: hovedsessionens anbefaling, godkendt af projektejeren

**Valgt:** hvert trin bygges og prøves på en frisk prod-kopi. Kode og DDL går til prod løbende, som i dag. Data
skrives til prod **én gang**, når hele vejen er grøn.

**Fravalgt:** at skrive hvert trin til prod med egen dataceremoni. Det giver mindst fire dataceremonier, og skjulte
data i prod giver næsten intet at se (anon og preview ser dem ikke). Fejl ville kræve en fortrydelse i prod i stedet
for en ny kørsel på kopien.

### 5.5 Henvisninger og unummererede: projektejerens valg (efter byggertjekket)

- **De 19 henvisninger til Reventlow forbliver tekst.** De er medvirkende i dokumenter (»vidne ved ridderen Hartwich
  von Reventlows salg«, »medlover for Hinrich von Reventlow«), ikke slægtskab og ikke samme person. `henviser_til`
  (#541) betyder »samme person på to poster« og kræver samme `samme_som`-komponent (`POSTMARKERING_KOMPONENT`).
  Henvisningerne står ordret i biografien, som Reventlow-biografiernes 16 omtaler af Walstorp og Muggele gør den anden
  vej. Fravalgt: et klikbart link med en ny relationsrolle. Det er ny funktionalitet, som Reventlow ikke har, og det
  kan blive en senere formidlingsopgave for begge veje (backlog).
- **De 5 unummererede efter VI-43 oprettes som medlemmer af slægten uden plads i stamtavlen.** Bogen: »Endvidere
  forekommer følgende medlemmer af slægten«. Det kræver en lille, generel udvidelse, »medlem uden koordinat« (S5).
  Samme behov kommer igen ved næste slægt og ved 1939's oversigtslinjer. Fravalgt: at udskyde dem med en disposition.
- **Alle otte unummererede poster i den udvidede import** får i L1a en kildepost, persona og S3-eligibility.
  De går til kort i L2 uden automatisk placering (projektejeren 2026-12-05).

### 5.6 Hvad en fortrydelse efterlader: projektejerens valg (efter Codex-review)

- **Påstandene slettes, men gemmes som fuld kopi** (projektejeren 2026-12-02). Fortrydes importen, forsvinder de nye
  personer, deres oplysninger og hvem-er-hvem-afgørelserne om dem fra databasen. Hver slettet række gemmes som fuld
  kopi i fortrydelsens audit.
- **Vindue efter publicering** (projektejeren 2026-12-02 efter Fables review).
  - Fortrydelse af hele importen kan ske, så længe importen er skjult. Efter publicering kan den kun ske, indtil
    vinduet lukker.
  - Vinduet lukker ved den første redaktionelle ændring (et fremmed `change_set`) på en række i importen, eller 14 dage
    efter publiceringen, hvad der kommer først. Lukningen registreres på importen.
  - Bagefter rettes pr. person med Redaktionens almindelige værktøjer, og »skjul igen« bevares som nødbremse.
  - Grunde: en genkørsel giver nye person-id'er, så links, der har været offentlige, dør (målarkitekturen: remint ikke
    stabile identiteter). I praksis blokeres fortrydelsen alligevel af den første rettelse. Et lukket vindue opfylder
    gate 8's krav om et deklareret vindue.
  - Fravalgt: at markere dem som trukket tilbage. Et faktum kræver et eksisterende subjekt (`schema.sql:26194ff`), så
    personer og fakta skulle blive liggende som skjulte »spøgelser«.
  - `assertion` har ingen statuskolonne.
  - Genkørsel ville blive afvist (`person_external_id` findes, `:4264`), og identitetsafstemningen ville finde
    spøgelserne som kandidater.
  - »Slet helt« sletter allerede påstande, også for publicerede personer.
- **Skelettet bliver stående** (projektejeren 2026-12-02). Slægt, linjer, stamtavleskema, entries og bogens spor
  (personas, mentions, record- og persona-placements med deres afgørelser) bliver liggende med `slaegt.status='inactive'`
  og genbruges ved næste kørsel. Appen viser dem ikke; API'et kan læse strukturrækkerne som i det accepterede vindue
  (§2 anti-mål). Fravalgt: også at slette placeringerne og lave dem forfra. Det sletter mere evidens og kræver flere
  undtagelser.

## 6. Design

### 6.1 Importen som enhed

En ny, generel enhed samler alle batches i én oprettelse. **Navnet er bygherrens valg;** arbejdsnavn
`private.creation_import`. Den har:

- id;
- kilde;
- profilsæt med sha'er;
- de slægter, importen opretter;
- status: `forberedt` → `delvist skrevet` → `skrevet` (skjult) → `publiceret` → `skjult igen` → `fortrudt`, plus et
  felt for, hvornår fortrydelsesvinduet lukkede (§5.6);
  - `delvist skrevet` (Fable fund 2): en kørsel, der dør midt i L5, efterlader en mængde finaliserede batches og
    måske én åben.
  - Den åbne batch afbrydes (abort, ruller sin transaktion tilbage). Fortrydelsen virker på enhver mængde
    finaliserede batches, så en halv import altid kan fjernes.
  - Restore er sikkerhedsnettet ved siden af (B1);
- aktør, slået op og ikke hårdkodet;
- tidsstempler.

Hver reimport-batch bærer importens id. Walstorp, Muggele og Revenfeld deler én import og én rendition efter
projektejerens beslutning 2026-12-05.

### 6.1b Afgørelsespakken (Fable fund 1)

Overgangen fra kopi til prod er designets hængsel, så den ligger i spec'en og ikke hos bygherren. Pakken leveres i
L0.

- **Indhold:**
  - frosset runner-output (modelforslag pr. record);
  - alle menneskets afgørelser: kort, redaktørkø og gennemsyn;
  - profiler med sha.
- **Nøgler:** stabile nøgler (record-nøgle, persona-nøgle, prædikat og indholds-hash), **aldrig** uuid, løbenummer
  eller person-id. Så overlever afgørelserne hver ny restore og overgangen til prod.
- **Afspilning:** hver kørsel på kopien og L5 i prod *afspiller* pakken. L5 kalder ingen model.
  - Faldgrube 6c-3: modelsvar er ikke stabile mellem kørsler. Den, der godkender, skal godkende det, der skrives.
- **Hashes:** gennemsynets og kortenes hashes beregnes over id-fri indhold.
- **Forældet input:** passer en afgørelses input-hash ikke længere, fordi Reventlow-data eller en profil er ændret,
  sendes den til projektejeren som nyt kort. Den genbruges ikke stiltiende.
- **Placering:** pakken med bogtekst ligger i den gitignorerede arbejdsmappe; dens manifest-sha i repoet (§6.5).
- **Genkørsel efter en fortrydelse** bruger samme pakke (§6.2 pkt. 6). Det er ikke en særskilt mekanisme.

### 6.2 Skrivelisten og fortrydelsen

*Omskrevet efter Codex-review 2026-12-02 (fund 1, 3, 4, 7, 8, 9) og projektejerens valg §5.6.* Første udkast lovede
»kun indsættelser« og »behold evidensen, slet personen«. Ingen af delene holdt mod koden:
- identitetsevents peger på personen (`schema.sql:1715`);
- publiceringsevents peger på narrativet (`:16043`);
- identitetens aktuelle række upsertes (`:12650-12665`);
- bindingsstatus opdateres (`:18367-18391`);
- personoprettelseskvitteringen slettes igen i samme transaktion (`:12565`).

**Regel 1: importen ændrer og sletter kun rækker, den selv har indsat.**
- Eksisterende rækker, især Reventlows, ændres og slettes aldrig. Nye rækker må pege på dem (en familiemedlemsrække
  til en Reventlow).
- **Navngivne mutable projektioner** står på skrivelisten med før- og efterværdi. Det er felter, importens egne
  writere ændrer på importens egne rækker:
  - identitetens aktuelle række;
  - narrativbindingens status;
  - narrativets `privat` og bindingens `published_at` (`private.narrative_record_publication`, sat af dens
    BEFORE-trigger ved publicering; `narrative` har ingen `published_at` — rettet efter L0-planens Codex-review);
  - `person.staged`, `person.levende`, `person.privat` (sat af ægtefællewriteren, `:23148`) og `person.koen` (S7);
  - `slaegt.status`.

  Listen er lukket, men **kataloget er facit**: den tabeldækkende sammenligning (nedenfor) skal finde præcis disse
  felter ændret og intet andet. Et felt, en writer ændrer uden at stå på listen, gør kørslen rød. Listen udvides så
  ved spec-ændring, ikke stiltiende.
- **Administrative livscykluseffekter** (status på batch, autorisation, nonce og import; `:4240`, `:5499`) er klassen
  `audit`. De bevares og fortrydes ikke; fortrydelsen sætter kun importens egen status til `fortrudt`.
- **Midlertidige rækker**, der indsættes og slettes i samme transaktion (personoprettelseskvitteringen), klassificeres
  som midlertidige.
- Visningscachen (`visning_*`) er projektion (invariant 4) og regenereres af triggerne.

**Regel 2: skriveliste med indhold.**
- Hver writer logger hver række, den indsætter eller ændrer: (import, batch, element, tabel, primærnøgle, klasse). Det
  gælder både kanoniske og `private.*`-tabeller.
- Ved finalize gemmes hver rækkes **indholds-sha** (efterbillede).
- Klasserne er:
  - `slettes` (importens kanoniske rækker og deres identitets- og publiceringsstrømme);
  - `skelet` (bliver stående, §5.6);
  - `projektion` (med navnene på de ændrede kolonner; før- og efterværdier gemmes kun for skeletprojektioner, dvs.
    projektion art `egen` på en tabel i klassen `skelet`, i dag kun `slaegt.status`. Andre UPDATEs har ingen værdier på
    listen, så den rummer ingen navne, tekst eller personfelter; Ruling 7, L0-planens designvalg 8);
  - `audit` (bevares altid: `reimport_event`, `change_set`/`change_event`, fortrydelsens egen post);
  - `midlertidig`.

**Fuldstændighed bevises, ikke antages** (Codex fund 3). En kvittering kan udelade det samme som skrivelisten. Derfor:
- På kopien køres hver leverance med en tabeldækkende før/efter-sammenligning af alle tabeller i `public` og `private`.
- Hver ny eller ændret række skal genfindes på skrivelisten med rigtig klasse.
- En katalogvagt i CI holder listen over tabeller og deres klasse ajour. Mønstret er `person_purge_kandidatkolonner`: en
  ny tabel eller kolonne, som en importwriter rører uden klassifikation, gør CI rød.
- **Polymorfe referencer** (Fable fund 6) kan ikke vagtes af fremmednøgler. Det gælder kolonner som `target_type` /
  `target_id` på `interpretation_promotion`, `subjekt_type` / `subjekt_id` på `fact` og `relation`s entitetspar. De
  står i et katalog, som vagtes på samme måde. Promotionsrækker, der peger på mål i klassen `slettes`, er selv
  `slettes`. Ellers ville en genkørsel blive afvist som allerede promoveret.

**Fortrydelsen** er én auditeret handling for hele importen. Den kræver en preview-sha af skrivelisten og
autoriseres som de øvrige writere.
1. **Forudsætninger** (kontrolleres under lås, se pkt. 2):
   - Importen er ikke offentlig. Er den publiceret, køres »skjul igen« (S11) først.
   - Fortrydelsesvinduet er ikke lukket (§5.6). Er det lukket, afvises fortrydelsen, og der rettes pr. person.
   - Ingen åben batch. En åben batch fra en afbrudt kørsel (`delvist skrevet`, §6.1) afbrydes først.
   - S12's formidling er fjernet ad sine egne veje: hændelser for importens narrativer og billedkoblinger via fortryd
     af deres change_sets. Den skrives efter publiceringen og står ikke på skrivelisten (S12).
   - Ingen række *uden for* skrivelisten peger på en række i klassen `slettes`, fx en redaktionel rettelse på en skjult
     person.
2. **Indholdskontrol under lås** (Codex fund 4):
   - Alle rækker på skrivelisten låses i fast rækkefølge (som `red_fortryd_change_set`, `schema.sql:11116-11178`).
   - Hver rækkes aktuelle indhold skal svare til det gemte efterbillede.
   - Ingen `change_event` fra et fremmed `change_set` må ramme dem.
   - Låsene holdes til COMMIT.
   - Enhver afvigelse stopper fortrydelsen med en liste til manuel disposition (målarkitekturen: »stopper systemet med
     en eksplicit recovery- eller manuel dispositionsopgave«).
3. **Klassen `slettes` fjernes helt** i omvendt afhængighedsorden.
   - Sletningen sker **strengt efter skrivelistens primærnøgler**, aldrig som »alt, der hænger på person X«. Antallet
     af slettede rækker pr. tabel skal være lig antallet på listen, ellers ruller fortrydelsen tilbage (Fable fund 6).
   - Personsletningens slettegraf (`person_purge_inventar`) bruges kun til rækkefølgen, og der er en egen
     slettetilladelse. Klassen omfatter:
   - personer, eksterne id'er;
   - fakta, påstande, citationer, konklusioner;
   - familier og medlemmer, medlemskaber, relationer;
   - nye godser, steder og organisationer;
   - personnarrativer;
   - **hele** identitets- og narrativpubliceringsstrømmen for importens personer (current-række og events);
   - promotionsrækker til slettede mål.

   Der skrives ingen `superseded`/`withdrawn`-versioner, og der efterlades ingen `rejected/not_a_person`-markør. Den
   ville spærre en genkørsel.

   **Undtagelsen fra invariant 1** står i decisions sammen med godkendelsen. Den er afgrænset sådan (Fable fund 10):
   - kun importens egne rækker;
   - kun mens importen er skjult eller inden for vinduet efter publicering (§5.6);
   - kun med indholdskontrol under lås (pkt. 2);
   - kun med komplet kopi i audit (pkt. 5).
4. **Klassen `skelet` bliver stående** (§5.6):
   - slægt, linjer, skema og entries;
   - rendition, records, observationer, klausuler og fortolkninger;
   - personas, mentions, record- og persona-placements med deres afgørelser.

   `slaegt.status` står som `inactive`. Projektionerne sættes tilbage til deres førværdi.
5. **Audit:**
   - Hver slettet række gemmes som **komplet** kopi (`to_jsonb` af hele rækken) i fortrydelsens egen audittabel, for
     både offentlige og private tabeller. `change_event.foer` er ikke nok: `log_change` fjerner registryets
     `skip_cols`, for `person` alle visningsfelterne (`schema.sql:10663`, `:10894-10900`; Codex runde 2 fund 3).
     Fortrydelsen kører desuden under et `change_set`, så Redaktionens historik viser den.
   - Audittabellen er et nyt lager af persondata. Den lægges i `private` uden grants til klienter og kommer på
     personsletningens inventar fra start (Fable fund 10). Så kan en senere GDPR-sletning af en person også fjerne
     kopierne, når vejen bruges for en slægt med levende personer.
   - Fortrydelsesposten har skrivelistens sha før, antal pr. tabel og klasse og state-sha efter.
   - `reimport_event` bevares.
6. **Genkørsel:**
   - En ny kørsel genbruger skelettet. `person_create` genbruger den eksisterende persona, mention og persona-placement
     (S5) og giver en ny person med identitet v1.
   - Fortolkninger og kortafgørelser genbruges gennem afgørelsespakken (§6.1b), hvis input-hash stadig passer. Resten
     afgøres igen.

**Hvorfor ikke bare `red_reverse_reimport`:** den fjerner kun navn og narrativ og efterlader person, eksternt id,
persona og placement (bilag B §3.2). Bygherren kan udvide den eller erstatte den. Kravet er adfærden ovenfor.

Dump og restore før hver prod-skrivning er sikkerhedsnettet ved siden af (pkt. 12, B1).

### 6.3 Vejens trin

Hvert trin er en eller flere batches under importen med autorisation, preview-sha, finalize og kvitteringer (rammen
fra #153). Trinene har betegnelsen S0-S13 for ikke at forveksle dem med roadmappens trin.

| Trin | Indhold | Genbrug / nyt |
|---|---|---|
| S0 | Slægt og struktur | **ny writer** |
| S1 | Kilde: r2, segmentering, records, eligibility | genbrug + profil + kode i `segment.py` |
| S2 | Klausuler | genbrug + profil |
| S2b | Personas for helposterne (uden identitet) | **generalisering** af publikationspersona |
| S3 | Fortolkning (alle kategorier) | genbrug + prædikater + profil |
| S4 | Record-placement | **generalisering** |
| S5 | Hovedpersoner | `person_create` udvidet |
| S6 | Ægtefæller | genbrug + udvidelse |
| S7 | Fakta | **ny writer** (kernen) |
| S8 | Familier og medlemskab | **ny writer** + genbrug |
| S9 | Godser, steder og organisationer | **ny writer** + opslag og kø |
| S10 | Narrativer og henvisninger | genbrug + lille udvidelse |
| S11 | Gennemsyn og publicering | **ny** aktivering |
| S12 | Formidling | generalisering |
| S13 | App (web, mobil efter paritetsregel) | ny klientkode |

**Kørselsrækkefølge** (Codex fund 2 og 11), afhængighedssorteret:

S0 → S1 → S2 → S2b → S3 → S4 → S5 → **S7a** → S6 → (S6's ægtefæller) S7a → S8 → S9 → **S7b** → S10 → S11 →
(efter publicering) S12.

- **S7a (kerne):** navn, fødsel, død og køn, lige efter personerne er oprettet, så rygraden har navne og familierne i
  S8 har køn (Fable fund 4).
- **S7b (resten):** de øvrige kategorier. Familier (S8) og opslagsposter (S9) ligger før, fordi et faktum kan pege på
  et sted (`sted_id`, `schema.sql:3628`) eller have en familie som subjekt (`:26194-26207`).
- **Generel regel: et faktum skrives i det første trin, hvor alle dets mål findes** (Codex runde 4 fund 2).
  - En fødsel eller død *med* sted kommer derfor i S7b, efter S9. Uden sted kommer den i S7a.
  - Faktummet skrives ét sted og opdateres aldrig senere (den lukkede liste i §6.2).
  - Promotionsreglen afgør trinnet ud fra faktummets mål, ikke ud fra kategorien.
- **Kandidatsøgning inden for importen sammenligner personas, ikke personer** (Codex runde 4 fund 1).
  - Kandidatgeneratoren læser navne fra kanoniske personer (`schema.sql:11364`). Importens egne personer har ikke
    navn, før S7a har kørt, og ægtefællerne får først navn efter S6.
  - Dubletter inden for importen findes derfor før oprettelsen, ved at sammenligne personas på S3's fortolkede navn og
    årstal og på postens kontekst.
  - Personas, der er samme person, samles i én klynge, og der oprettes én person pr. klynge. Usikre klynger går på
    kort.
  - Søgningen mod eksisterende prod-personer (Reventlow, ingifte) bruger generatoren som i dag.
  - Så afhænger dedupliceringen ikke af rækkefølgen.
- Leverancerne (§6.5) er udviklingsrækkefølgen. Kørselsrækkefølgen gælder hver fuld kørsel på kopien og i L5.

**S0 — Slægt og struktur.** En ny writer (arbejdsnavn `structure_create`) opretter ud fra en profil:

- `slaegt` (navn, sorteringsnavn, slug);
- rod-`lineage` med `slaegtsnavn` uden partikel (som Reventlow: »Walstorp«, »Muggele«);
- linjerne VI og VII under Walstorp-roden og VIII under Muggele-roden, med `source_id = 1`, `slaegt_id` og bogens
  `canonical_label`;
- `lineage_scheme` (slægt, kilde 1, `stamtavle`) pr. slægt med entries VI, VII og VIII og `entry_lineage`.

**S0 skriver kun struktur, ingen kildepåstande** (Codex fund 10): renditionen findes først i S1. `adelsnavn`
promoveres i S7 (se dér). Hermed er `post_load_fixup.R`s linjedel overflødig.

Slægten skal være usynlig for læsere indtil publiceringen. **Mit valg:** `slaegt.status='inactive'` indtil S11, så
`historical` (uddød). Appens slægtsliste (S13) viser kun `active`/`historical`. Bygherren skal efterprøve, at ingen
anon-læser i dag viser `inactive`. Strukturen er skelet og bliver stående ved en fortrydelse (§5.6). En genkørsel
genbruger den og opretter den ikke på ny.

**Omfang efter Task 12d (projektejeren 2026-12-05).** Revenfeld (s. 404–412) deler import og L1b–L5
med de to oprindelige slægter. S0 får en tredje struktur med én stamtavle-entry for kapitlet uden
trykt linjeoverskrift. S1 bruger den udvidede r2-rendition under nøglen `daa-2018-20-pdftotext-r2-7b`
med de hidtidige sider og s. 404–412. Den tilføjer indledningen på s. 404, 25 nummererede poster og tre
unummererede poster. Én står før nr. 1 og to efter slutlinjen på s. 409. S4 bruger den trykte
kapiteloverskrift på s. 404 som stamtavlens øverste anker og placerer de 25 nummererede poster.
De tre unummererede går til kort i L2.
Heraldik og den øvrige tekst bevares i renditionen til senere led. Årstalsundtagelsen omfatter alle
tre slægtsafsnit. De oprindelige målinger nedenfor beskriver s. 370–384. Task 13 angiver de samlede mål.

**Godkendelse i L1a (projektejeren 2026-12-05).** Projektejeren godkender de maskinelt dannede afgørelser
samlet ved den kanoniske sha for hver af de to pakker `pakke.json` og `s3-pakke.json` i Task 13.
Indholdsuenigheder håndteres i L2.

**S1 — Kilde.**
- **Rendition r2** på kilde 1 (`daa-2018-20-pdftotext-r2-7b`, egen sha) med absolutte PDF-sider:
  - stamtavle, indledning og øvrigt materiale på s. 370–384 og 404–412;
  - indledning, heraldik og tysk tekst om slægterne (s. 21-23, 44-48);
  - segl s. 54;
  - noterne s. 400-401.
- **Records:**
  - 93 nummererede `person_post`-records følger de trykte poster;
  - 8 unummererede `person_post`-records bruger den eksisterende nøgleform for poster uden bognøgle
    (`record-<uuid>`, så nøglen ikke vises som citatetiket). Fem står efter VI-43, én står før nr. 1 i det tredje
    afsnit og to står efter slutlinjen på s. 409;
  - billedteksterne på s. 379-380 er ikke poster;
  - **indledningen om hver slægt** (s. 21, 22 og 404) får én record pr. slægt af en ny, generel art (arbejdsnavn
    `slaegt_tekst`) med helpost og mention. Den går gennem S2 og S3 med en fortolkningsprofil, der kun må foreslå
    slægtsudsagn (`adelsnavn`), og er grundlaget for S7's adelsnavn og S10's slægtsnarrativ (Codex runde 2 fund 4);
  - de øvrige sider (heraldik, tysk tekst, segl, noter) bliver tekst-occurrences, som S10 binder.
- **Segmenteringsprofil i `segment.py`** (bilag C §2.4):
  - linjeoverskrifter med små bogstaver;
  - eksplicit VIII;
  - `noise_rule = page_header`;
  - VI-43's efterskrift afgrænses.
- **Spec'ens første måling:** den tørre segmentering af s. 370-384 gentages med et script **i repoet**, så tallene
  (68 + 5, VI 43 / VII 10 / VIII 15) står som en reproducerbar test. Mellemfilerne fra 1/12 er tabt.
- **Eligibility-ledger:** alle 104 records klassificeres. Teksten må sendes til en model, fordi den er publiceret og alle er døde
  (decisions 2026-11-05/22).

**S2 — Klausuler.** En ny klausulprofil for r2. Sidehovedmønsteret, der i dag er Reventlow-literal
(`extraction-profiles.json:278`, `:1040`), bliver profildata. Tør kørsel og røgtest som i 6a.

**S2b — Personas for helposterne** (§5.1, Codex fund 2).
- `write_publication_persona` (`schema.sql:20306ff`) kræver i dag en person og en publiceret narrativbinding. Den
  generaliseres, eller får en søsteroperation, så den kan give en helpost uden person en persona **uden identitet**.
- Personaen bindes til helpostens **eksisterende** primære mention fra S1. Nøglen dannes af profilens
  `persona_key_prefix` + record-nøglen.
- **Faldgrube:** `ensure_reimport_source_evidence` (`:4133ff`) laver selv ny occurrence, observation og mention, hvis
  de mangler. S2b og S5 skal genbruge S1's, ellers finder S3 ikke personaen. Det testes eksplicit.
- De 8 unummererede og VI-22 får personaer som de øvrige personposter.
- Personaerne er skelet (§5.6).

**S3 — Fortolkning.**
- Forslagswriteren finder hovedpersonens persona gennem helpostens primære mention (`:5311-5315`). Den findes fra S2b.
- Runneren (`evidence_runner.py`, `gpt-6.1-terra`, eskalering `gpt-6.2-sol`) kører på de 104 records med en ny profil,
  hvis prompt dækker alle kategorier i mål 2.
- Forslagsprofilerne `daa-2018-20-r2-interpretation-proposal-v3.json` og
  `daa-2018-20-r2-slaegt-tekst-interpretation-proposal-v3.json` bruger tabellen i
  `afvisningsregel.praedikat_stavevarianter` efter afgørelsen 2026-12-06. De læser `mention.organization`
  som `mention.organisation` før claim-valideringen. Valgreglen sammenligner de gyldige claims efter
  omskrivning. Kopibeviset viser antal omskrevne og antal frasorterede ukendte prædikater pr. post og i alt.
  `PRINCIPAL_UDEN_PERSONA` og `ROLE_UNKNOWN` stopper fortsat.
- Senere runders regler bliver fortolkningsregler:
  - datoer gennem `dato-markoer-v2` og `derive_date_info` (K9, E10);
  - titel adskilt fra navn med ældre titelord (ridder, væbner, hr.) (E8);
  - perioder for besiddelser læses ordret, inkl. »-†«, »-1428-« og »ca.«;
  - ejerform er en rolle, og der angives ingen erhvervelsesmåde, som bogen ikke selv angiver (#471-tjeklisten);
  - henvisninger forstås som henvisninger, ikke som nye personer (E12).
- Nye prædikater, hvor de mangler: floruit, dødsårsag, adling, klosterindgang og skilsmisse.
- **Formen måles, før et menneske ser kort:** markørforskelle er ikke uenighed (faldgrube fra 6c-2).

**S4 — Record-placement.**
- `placement_ceremoni.sql`s to spærringer generaliseres. Ceremonien nøgles på (slægt, kilde) i stedet for »præcis ét
  stamtavleskema pr. kilde« (`PLC_PRE_SCHEME`, `:285-287`). Den må tilføje records til en kilde, der allerede har
  placements, afgrænset til importens records (`PLC_PRE_FASE`, `:201-205`).
- Søsterscripts med samme mønster gennemgås: `etiket_ceremoni.sql:163`, `placement_eksport.sql:34`,
  `record_persona_ceremoni.sql:210`.
- **Afgrænset til importen og på skrivelisten.** I dag skriver ceremonien nye ledger-versioner for alle personer med
  eksternt id i kilden og revaliderer kildens publicerede biografier. For importen må den kun skrive for importens
  records. Det, den skriver, kommer på skrivelisten. Den gøres derfor til en batch-writer under importen (L1a), ikke
  kun til et generaliseret psql-script. **Mit valg.** Kun sådan kan §10.3 og §10.4 bevises.
- **Krav:** en tør kørsel på kilde 1 med Reventlow alene giver samme resultat som i dag.
- Header-profil for r2 (slægtled, linje og nummer).
- `kuld`-romertal (»Fjerde slægtled, I, nr. 9-11«) skal skelnes fra linjeromertal.

**S5 — Hovedpersoner.** `person_create` for hver hovedrecord: én person med eksternt id, persona-placement, identitet
(`person_create`) og narrativ-draft. Personen er `staged`. Udvidelserne:

- **Genbrug af persona** (§5.1, Codex fund 9). I dag indsætter `person_create` personaen og mentionen ubetinget
  (`:4278-4279`). Den får en gren, der genbruger S2b's persona og mention. Er der allerede en accepteret
  persona-placement (fra en tidligere kørsel, der er fortrudt, §6.2 pkt. 6), genbruges den også. Identiteten skrives
  som v1 på en identitetsstrøm, som fortrydelsen har slettet helt. Det kræver, at oprindelsen `person_create` fortsat
  kan forvente version 0 (`:12559-12561`).
- **Skriveliste og importid** (§6.2).
- **Kandidatgate som for ægtefæller** (Fable fund 5). Før `person_create` kører kandidatgeneratoren for hver
  hovedpersona mod eksisterende prod-personer. Klyngningen inden for importen (kørselsrækkefølgen) dækker hovedposter
  og ægtefæller samlet, så en ægtefælle, der også har sin egen post, bliver én person.
  - Ingen kandidat giver regelafgørelsen »ny person« med regelversion i evidensen. Mindst én kandidat giver et kort.
  - Antagelsen »en ny slægt har ingen bestand« holder for Walstorp (0 navnetræf), men ikke for næste slægt.
    Rantzau har fx ca. 60 rækker i prod som ingifte.
- **Dødsgrundlag (G14):**
  - Personen oprettes kun med `levende=false`, hvis recorden har et kildebundet grundlag: et dødsfaktum eller
    mindst ét årstal, og alle årstal er ≤ grænsen.
  - Grænsen bliver profildata. Default er `relation_person_create`'s aldersregel, 1906.
  - Uden grundlag oprettes ingen person, og recorden går på kort.
  - Reglen gælder kun personens egen række, aldrig globalt (E15).
- **Navn gennem S7's fakta-writer, ikke gennem navnefuldførelsen.** Cutover-kravet om præcis ét `name_completion`-barn
  (`red_activate_reimport_batch`, `:6052ff`) erstattes for importen af S11's aktivering. **Mit valg:** én fælles vej
  for alle fakta, så navn ikke er en særgren. Det gælder også ægtefæller (S6). Kernen af `fact_create` (navn, fødsel,
  død, køn) bygges derfor i L1b og ikke i L2 (Fable fund 4). Ellers er rygradens personer navnløse og kan hverken
  gennemses eller bruges som kandidater.
- **Medlem uden koordinat** (projektejerens valg, §5.5): de 5 unummererede efter VI-43 oprettes med en
  placement-rolle (arbejdsnavn `unplaced_member`). Den giver slægtsmedlemskab, men ingen linje, slægtled eller nummer,
  og ingen persona-placement i stamtavlen. `person_create` accepterer rollen, når record-placementen er accepteret og
  bærer kun slægt og eventuel linje. Spærringen `PLC_PRE_UNIK` (højst én unummereret pr. gruppe) gælder ikke for
  rollen. Læseren ser dem under slægten, ikke i stamtræet. Generel; ingen literaler.
- **VI-22 »NN«** er en nummereret, navnløs person. Den oprettes med navnet ordret som bogen skriver det. »Gift med
  NN« (12 i VI, 4 i VIII) skaber derimod ingen person (S6).

**S6 — Ægtefæller.**
1. Relationspersonas for alle ægteskabsfortolkninger med ny relationsprofil for r2.
2. **Dækningsgate:**
   - Hver af de 30 posters »Gift«-forekomster skal ende som enten en persona eller en udtrykkelig disposition:
     `med NN` → ingen person; ingen navn → ingen person.
   - Gaten tæller og stopper ved huller.
   - Det er her, de 97 Reventlow-huller ikke må gentage sig.
3. **Identitet:**
   - Kandidatgeneratoren kører mod hele prod, både Reventlow og ingifte slægter som Rantzau, Ahlefeldt og Sested.
   - **Inden for importen klynges personas før oprettelsen** (kørselsrækkefølgen, regel om personas). Den samme
     ægtefælle nævnt på flere poster (fx VI-9, VI-43, VII-4, VII-6) bliver én klynge og én person (Fable fund 5).
   - **Findes der en kandidat, går ægtefællen på kort.**
   - Findes der ingen, er afgørelsen »ny person« efter en navngiven regel med regelversion i evidensen (G7).
     Målarkitekturen kræver en eksplicit afgørelse, ikke fravær, og regelafgørelsen er eksplicit.
4. **Oprettelse:** `relation_person_create` udvides:
   - skriveliste;
   - dødsgrundlaget fra S5;
   - ingen cutover-mangel, fordi aktiveringen sker i S11.
   - Titelforbud og aldersregel bevares.
   - Navnet skrives af `fact_create` som for hovedpersoner (én navnevej). Den eksisterende navneregel bliver en regel
     i fortolkningen.
   - Vielsesfamilien oprettes af S8, ikke af denne writer, så familier har én vej. **Mit valg.**

**S7 — Fakta (kernen).** En ny writer (arbejdsnavn `fact_create`) promoverer en accepteret fortolkning til et **nyt**
mål: `fact`, uforanderlig `assertion` med `date_min`/`date_max`/kvalifikator/`date_raw`, `citation` med side og ordret
citat, og `conclusion`.

- **Promotionsregler er data** (`private.interpretation_promotion_rule`). Nye regler for alle kategorier i mål 2, der i
  dag kun har prædikat (bilag A §4: dåb, begravelse, dekoration, embede/erhverv, floruit, dødsårsag, adling,
  klosterindgang, tilnavn, fødenavn og skilsmisse).
- **Strukturelle kategorier** (embede → `organisation`, gods → `estate`, sted → `place`) promoveres til en relation til
  en opslagspost, som S9 har afgjort. `fact_create` slår aldrig selv op og opretter aldrig selv en opslagspost.
- **Adelsnavn** (Codex fund 10): »von Walstorp« og »von Muggele« promoveres fra S3's fortolkning af slægtens
  `slaegt_tekst`-record (S1) med citat i r2 (s. 21-22) efter en ny promotionsregel. De lægges som `adelsnavn`-faktum på **hver ny linje** (VI, VII, VIII), som Reventlow har
  det på IV og V. Grunden er, at `personensAdelsnavn` læser personens egne linjer
  (`packages/core/src/adelsnavn.ts:80-85`). Hermed er E6-runbooken overflødig.
- **Køn** (`person.koen`, arbejdsværdi) sættes af importen ud fra en navngiven regel: bogens »søn/datter«, ægteskabets
  modpart og titelord. Kan reglen ikke afgøre, går posten på kort (E7).
- **Cachen** (`visning_*`, floruit) regenereres af de eksisterende triggere (E3-E5). Der skal ikke køres noget.

**S8 — Familier og medlemskab.**
- En ny writer (arbejdsnavn `family_create`) opretter forældrefamilier ud fra stamtavlens struktur: forælderens post
  og »Børn:«-listen med `kuld` samt `relation.child`/`relation.parent`.
- Den opretter vielsesfamilier ud fra `relation.marriage` med ægteskabsnummer (`relation_marriage_ordinals`).
- Familier kan pege på eksisterende Reventlow-personer. Medlemsrækken er ny, og Reventlow-personen ændres ikke.
- **Rækker, der bliver synlige gennem en allerede offentlig person, skrives først ved aktiveringen** (S11; Codex fund
  5). RLS på `family_member` følger kun personens egen offentlighed (`db-rls.sql:499-500`), og fakta følger
  subjektet. En medlemsrække til en offentlig Reventlow eller et faktum på en matchet eksisterende ægtefælle ville
  ellers være læsbar straks.
  - Antallet måles i L1a. Det forventes at være 0, fordi bilag C ikke fandt eksisterende Walstorp- eller
    Muggele-personer i prod.
  - **Mit valg (Fable fund 12):** først bygges kun en fail-closed stopregel. Er antallet over 0, stopper importen før
    skrivning.
  - Mekanismen, der forbereder i S8/S7 og skriver i S11, bygges først, når en måling kræver den.
- **Medlemskab:** den eksisterende `red_promote_placement_memberships` (generel pr. kilde, produktionsverificeret)
  skriver i dag under eget `change_set` med `ON CONFLICT DO UPDATE` for hele kilden. For importen gøres den til en
  batch-writer, der kun indsætter for importens placements og fører skrivelisten (som S4). Medlemmer uden koordinat
  (S5) får kun `person_slaegt_membership`.

**S9 — Godser, steder og organisationer.** En ny writer (arbejdsnavn `lookup_resolve`) følger #471-tjeklisten
(`ny-udgave-erfaringer.md` »Krav til næste import«):

- Opslag på **alle** gemte navneformer, inkl. navne med parentes (»Glasau (1689)«).
- Ét entydigt match bindes.
- Ukendte eller tvetydige former går i en **redaktørkø** (godsredigeringen, #555) som kort. Projektejeren afgør:
  eksisterende gods, nyt gods eller ikke et gods.
- Kun afgjorte, nye opslagsposter oprettes, og de kommer på skrivelisten.
- Godsets navn er kun godsets eget navn. Periode og ejerform hører på ejerforholdet.
- Bogens fulde navneform gemmes som citat.
- Bilag C §3.4 viser 6 eksisterende godser og ca. 15 nye.

**S10 — Narrativer og henvisninger.**
- Hovedpersonernes narrativer er allerede draft fra S5. Slægtens indledning (s. 21-22) bliver slægtens narrativ.
  `SLAEGT_SUBJEKT_ID=1`-sentinellen i Redaktionen og `fetchAbout` gøres slægtsbevidst (bilag D pkt. 4).
- **Slægtsnarrativet skrives med `privat=true`** (Codex fund 6). Record-bindingen tillader kun personsubjekter
  (`:3762`), andre subjekter går direkte gennem læsegaten (`:19130-19135`), og `slaegt` er altid offentlig. S11 sætter
  `privat=false`, og »skjul igen« sætter `true` igen. Ændringen er en projektion på skrivelisten (§6.2).
- **Noterne s. 400-401 står pr. postnummer.** Bygherren afgør, om de bindes som note på personens narrativ eller som
  kildeoccurrences. Begge er inden for rammen.
- **Henvisninger til Reventlow forbliver tekst** (projektejerens valg, §5.5). De 19 henvisninger til 12
  Reventlow-personer (bilag C §3.1) står ordret i narrativet og bliver ingen relation.
- **Henvisningsposter inden for de nye slægter:** er en post en henvisning til *samme* person på en anden post (»se nr.
  N«), skriver importen `henviser_til` og `samme_som` til hovedopslaget i stedet for en ny, ukoblet person. Det er
  #541's rodårsagsregel (decisions 2026-12-01, henvisnings- og fejlposter), og koden er i main. Antallet i s. 370-384
  måles i S1; det kan være 0.
- **De 16 omtaler af Walstorp/Muggele i Reventlow-narrativer** (E11) kobles ikke automatisk. De listes i
  gennemsynet.
- **Tryk-afvigelserne registreres** som kendte afvigelser uden at ændre Reventlow-data: s. 97 »VI nr. 9«, s. 122
  »VIII nr. 21« og indledningens VI/I-forveksling.

**S11 — Gennemsyn og publicering.**
1. **Samlet gennemsyn** (projektejerens valg):
   - én interaktiv HTML-side pr. import med alle personer, hver med bogens tekst og side, oprettede fakta, familier,
     placering, godser, henvisninger og de kort, der blev afgjort;
   - filter og markering pr. person (ok / ret / spørgsmål);
   - eksport hash-bundet til de viste data (memory: afgørelsesark skal være interaktive og hash-bundne).
   - En markering »ret« blokerer publiceringen, til den er håndteret med en ny kørsel på kopien.
2. **Aktivering:** en ny, importbundet aktivering (G12) gør følgende:
   - sætter `staged=false` for præcis importens personer;
   - sætter `slaegt.status` til `historical` og slægtsnarrativets `privat=false`;
   - skriver eventuelle udskudte rækker, der peger på allerede offentlige personer (kun hvis mekanismen er bygget,
     S8);
   - publicerer importens personnarrativer gennem narrativ-writeren.

   Alt kommer på skrivelisten. `red_publicer_udgave(1)` må **ikke** bruges, fordi den afstager alt staged i kilde 1
   (bilag B G12).
3. **Skjul igen:** modstykket sætter `staged=true`, `slaegt.status='inactive'` og slægtsnarrativets `privat=true`.
   Det fjerner de udskudte rækker og fortryder narrativ-publiceringen ad den dedikerede vej. Først derefter er
   fortrydelsen i §6.2 tilladt.

**S12 — Formidling (efter publicering).** **Mit valg:** S12 er et selvstændigt skridt efter publiceringen. Det har
sine egne fortrydelser og står ikke på importens skriveliste. Hændelser afledes af publicerede narrativer, og billederne
skrives med `change_set` pr. billede, som Redaktionen kan fortryde. Skal importen fortrydes, fjernes S12 først (§6.2).
Begge prøves på kopien før L5 (§6.5) med en midlertidig publicering dér.
- **Hændelser (E1):** `/daa-haendelser` kører på importens nye narrativer. Det skal efterprøves, at
  `load_haendelser.R` kan merge et delsæt uden at røre Reventlows markeringer. Det er kun påstået i SKILL.md.
- **Billeder (E2), mit valg efter Fables forenkling:**
  - De 3-4 billeder kobles i Redaktionen med de almindelige `red_*`-værktøjer: segl s. 54 (VI-4, VIII-2), medaljen
    s. 379 og gravpladen s. 380.
  - De tre billeder, der allerede ligger skjult i prod (VI,4; VIII,2; VI,39; forundersøgelsen §2.3), genbruges. Der
    kobles til de eksisterende `media`-rækker; der oprettes ikke nye.
  - Billedværktøjet med udgavenavn (`billeder_2018_20.py`, `R/billeder-2018-20-load.R`) bliver liggende urørt og
    bruges ikke af den samlede vej. At generalisere det, så sideinterval, kilde og kreditlinje kommer fra profil, aktør
    slås op og personkobling sker via placement, står i backlog til den første slægt med en billedsektion.
  - Dataparitet er opfyldt.
- Floruit- og visningscachen kører selv.

**S13 — App.** Bilag D's syv punkter under »Skal ændres«:
1. slægtsregister fra `slaegt` i stedet for `SLAEGTER` (`web/src/data/nav.ts:47`);
2. slægtsfilter på model, forside og startkæde;
3. `PersonSide` udleder slægten af linjen;
4. `fetchAbout` pr. slægt;
5. `model.slaegtsnavn` pr. slægt;
6. skemadata (dækket af S0);
7. præsensfanen skjules for slægter uden præsensliste.

Tests på »von«-navne i `formelNavneform` og `slutterPaaSlaegtsnavn` (bilag D, »Uafklaret«). Mobil følger
paritetsreglen: samme PR eller et issue på »mobil:«-linjen.

### 6.4 Kort: hvornår maskinen spørger

| Situation | Kort |
|---|---|
| Segmentering afviger fra facit (93 + 8, fordeling pr. linje) | ja, før S2 |
| Hovedperson eller ægtefælle med mindst én identitetskandidat i prod, eller en usikker klynge af personas i importen | ja |
| Godsets, stedets eller organisationens navneform er ukendt eller tvetydig | ja (redaktørkø) |
| Fortolkning: modelforslag og regel er uenige om indhold (ikke kun form) | ja |
| Køn eller dødsgrundlag kan ikke afgøres af reglen | ja |
| Alt andet | nej, men det står i det samlede gennemsyn |

Kortene bygges med bogens tekst, side og slægt fra start (faldgrube: ulæselige kort). De er interaktive HTML med
hash-binding, og én token-fil pr. linje.

### 6.5 Vejen til prod

**Leverancer.** Rækkefølgen følger decisions pkt. 10: rygrad → fakta → godser og embeder → formidling. Hver leverance
er en plan og en eller flere PR'er. Hver har sit færdigbevis **på en frisk prod-kopi**.

| Leverance | Indhold | Færdig når (på kopi) |
|---|---|---|
| L0 Fundament | Import-enhed (§6.1), afgørelsespakke (§6.1b), skriveliste med klasser og indholds-sha, tabeldækkende før/efter-sammenligning, katalogvagter (tabelklasser, polymorfe referencer), generel manifestbygger og runner | Sammenligningen finder hver skrevet række på en syntetisk kørsel; vagterne er røde for en uklassificeret tabel; pakken afspilles to gange med samme resultat |
| L1a Evidens | S0, S1 (inkl. tør segmentering i repoet), S2, S2b, S3, S4 som importafgrænset batch-writer | 3 strukturer, 104 records med klausuler og forslag, 101 personaer, 44 headeroperationer og 93 placeringer. Reventlows preview svarer til dagens resultat. Antallet af udskudte rækker er målt. |
| L1b Rygrad | S5 (kandidatgate, genbrug af persona, dødsgrundlag, `unplaced_member`), S7a (navn, fødsel, død uden sted, køn), klyngning af personas, S6, S8 som batch-writer, S11's aktivering og skjul igen, **fortrydelsen** (§6.2) | 101 personposter dækket af personer med navn, familier og medlemskaber eller af dispositioner. Dækningsgate og rundtur er grønne. |
| L2 Fakta | S7b (alle ikke-strukturelle kategorier; dem, bogen ikke har, på opdigtede data) | Hver accepteret fortolkning er promoveret eller har en navngiven grund; rundturen grøn |
| L3 Godser og embeder | S9 + strukturelle promotioner | Redaktørkøen er tom og afgjort; ingen nye dubletter; rundturen grøn |
| L4 Formidling og app | S10, S12, S13, samlet gennemsyn | Gennemsynet er godkendt (hash); appen i prod viser hver slægt for sig og er prøvet mod en kopi i tre tilstande; rundturen grøn |
| L5 Prod | Én dataceremoni og publicering; derefter S12 (hændelser, billeder) som eget skridt | §10 |

**Rundturen i hvert kopibevis** (Fable fund 3):
- skriv → aktivér → skjul igen → fortryd → genkør;
- kontrol af den reversible state-sha (§10.4) efter fortrydelsen;
- samme resultat ved genkørslen.

Rundturen køres fra L1b i hver leverances bevis og i L5's generalprøve på samme dump. Så er fortrydelsen bevist på
rigtige data, før prod skrives, og det koster ingen ekstra ceremoni. Fortrydelsen færdiggøres i L1b, når de rigtige
writere findes, ikke abstrakt i L0.

**Forudsætninger for L5** (Fable fund 8):
- Web med slægtsfilter (S13) er i prod og prøvet mod en kopi i tre tilstande: skjult, publiceret og fortrudt.
- Mobil er dev-only og følger paritetsreglen.
- `db-verify` og Redaktionens køer tåler de rækker, skelettet efterlader: personas uden identitet og placements uden
  person.

**Ceremonitid** (Fable fund 2): L5 er mindst 12 batches i én ceremoni. Prod er 25-40 gange langsommere end
stand-in'en for mange små writerkald, og `statement_timeout` er 2 min. Generalprøven måler tiden og ganger med
prods faktor. Passer kørslen ikke i ét vindue med skrivefrys, deles L5 i flere ceremonier på samme dump-vindue.
Status `delvist skrevet` (§6.1) dækker afbrydelse.

**Realisme** (Fable fund 11): skønnet er 4-6 uger med mindst 5 DDL-ceremonier, altså dyrere end trin 6 målt i
kodeomfang, men med færre dataceremonier. Største overskridelsesrisiko:
1. L1b's sletning i evidenslaget mod uforanderlighedsvagterne;
2. L1a's bogform og omskrivningen af placement;
3. DB-frys for de andre sessioner i hele perioden.

**DDL undervejs.** Hver leverances DDL går til prod med den sædvanlige ceremoni og generalprøve, før dens PR
merges (memory: merge før prod-DDL lægger siden ned).

**Kort spor 2 før enhver finalisering** (2026-12-03, decisions samme dato): blokken `kort-spor2-koordinater` (nye
kolonner på `place` og `estate`) skal i prod, før nogen 7b-import finaliseres. Efterbilledets sha dækker hele rækken,
så kolonner lagt til efter en finalisering ville ugyldiggøre dens fortrydelse.

**Andre sessioner: frysning kun i ceremonivinduer** (projektejeren 2026-12-02; justerer decisions 2026-12-01 pkt. 9).
- **Frysningen gælder kun ceremonivinduerne:** fra 7b's generalprøve, til prod-ændringen er lagt og verificeret, ved
  hver DDL-ceremoni (ca. 5-6) og ved L5's dataceremoni. Typisk 1-2 dage ad gangen.
- **Mellem vinduerne** må andre sessioner lægge databaseændringer i prod, men de skal være i main, før 7b's næste
  generalprøve starter. 7b fletter main ind og tjekker origin/main før push og før prod-DDL (memory: parallel
  DB-ændring ugyldiggør generalprøve). Lander en ændring lige før en planlagt generalprøve, flyttes 7b's generalprøve.
- **Varsling:** hovedsessionen giver de øvrige sessioner besked før hvert vindue, første gang ved L0's første
  DDL-generalprøve.
- Igangværende DB-arbejde (#389/#566, #422's måling) bør i prod før L0's første vindue. Det er ikke et krav.

**Data på kopien.** Hver leverance køres på en ny restore af prods seneste dump. Kortene afgøres der.
- Kort og afgørelsesfiler med bogens tekst lægges i den gitignorerede arbejdsmappe (`work_2018_saerudgave/`), ikke i
  repoet. Repoet er offentligt, og bogen er ophavsretligt beskyttet; at teksten er publiceret, giver ikke ret til at
  genudgive den.
- Kun hashes, tal og værktøjet kommer i repoet. **Mit valg.**

**L5, den ene dataceremoni:**
1. Dump med `age`-kopi.
2. Generalprøve på en kopi af samme dump.
3. Kørsel mod prod (skjult).
4. Kontrol af, at skrivelistens indhold er lig generalprøvens over de id-fri indholds-hashes fra afgørelsespakken
   (§6.1b).
5. Læsertid som anon.
6. Publicering (S11) som eget, kort skridt efter projektejerens ja.

**Forældede afgørelser.** Afgørelser fra kopien er bundet til hashes af deres input gennem afgørelsespakken (§6.1b),
også de Reventlow-personer, en ægtefælle peger på. Har Redaktionen ændret et input mellem kopi og prod, er afgørelsen
forældet. Den går som nyt kort til projektejeren og genbruges ikke stiltiende (målarkitekturen, »Genkørsel, stale
beslutninger«).

### 6.6 Generalitet

- **Profiler er data:**
  - udgave/rendition;
  - segmentering;
  - klausul;
  - fortolkning;
  - relationspersona;
  - header;
  - struktur (S0's slægter og linjer);
  - dødsgrænse;
  - billedsider.
  Profilnavne må indeholde udgaven, fordi de er data. Funktioner, tabeller, scripts og CI-jobs må ikke.
- **Én generel manifestbygger og runner** afløser `build_production_write_manifest_1939_v50.py` og
  `build_name_completion_manifest_1939_v50.py` (G15). Den bygger på `apply_reimport_helpers.R:321/:401`.
- **Aktøren slås op** (»den ene `profiles.rolle='redaktion'`«), aldrig en hårdkodet uuid.
- **Intet i vejen må afhænge af `~/.private`.** Runnere ligger i repoet uden data.
- **Writer-inventaret** (`test-reimport-writer-source-inventory.R`) klassificerer de nye profilseeds (faldgrube #281).

## 7. Hvad der ændres hvor (oversigt for planen)

| Område | Ændring |
|---|---|
| `schema.sql`, `db-migrations.sql`, `db-verify.sql`, `db-rls.sql` | Import-enhed og skriveliste; writerne `structure_create`, `fact_create`, `family_create` og `lookup_resolve`; persona-trinnet S2b (generaliseret publikationspersona); udvidelse af `person_create` (genbrug af persona, mention og placement; `unplaced_member`) og `relation_person_create`; placement og medlemskab som importafgrænsede batch-writere; aktivering, skjul igen og fortrydelse; nye promotionsregler og prædikater. Reglerne er data, men CHECK'en på `interpretation_promotion_rule` låser i dag faktatyper og modes, så nye kategorier kræver også DDL; profilseeds. Nye `red_*` på de **tre lister** (memory). Ingen nye anon-grants forventes |
| `.claude/skills/daa-extract/` | `segment.py`-profil, klausul-, fortolknings- og header-profiler, generel manifestbygger, tør-segmenteringstest |
| `X/scripts/placement_ceremoni.sql` + søsterscripts | (slægt, kilde)-nøgle og import-afgrænsning |
| `tools/` / `R/` | Afgørelsespakke og afspiller; hændelser på delsæt; kortbyggere for korttyperne; gennemsynsside. Billedværktøjet røres ikke (S12) |
| `web/`, `packages/core`, `mobile/` | S13 |
| `tests/` | katalogvagt for skrivelistens tabelklasser (mønster `person_purge_kandidatkolonner`); tabeldækkende før/efter-sammenligning som værktøj til kopien |
| `docs/` | decisions-post (godkendelse + undtagelsen i §6.2 pkt. 3), runbooks pr. ceremoni, `ny-udgave-erfaringer.md` 7b-afsnit, status og roadmap |

## 8. Risici

- **Opret-benet er det største nye stykke kode siden #153.** Risikoen er spredt over fire nye writere. Hver får
  negativtests for: ingen ændring af fremmede rækker, skrivelisten fanget af den tabeldækkende sammenligning, og
  forældet input.
- **Fortrydelsen sletter i evidenslaget** (identitets- og publiceringsstrømme). Den genbruger personsletningens
  slettegraf, men med egen tilladelse. Fejl her rammer kun importens egne rækker, fordi indholdskontrollen under lås
  (§6.2 pkt. 2) stopper alt, der er ændret udefra.
- **Generaliseringen af placement-ceremonien kan ramme Reventlow.** Tør kørsel på kilde 1 med Reventlow alene skal give
  dagens resultat (S4).
- **Modelvariation mellem kørsler** (faldgrube 6c-3). Valgreglen fastlægges før første kørsel, og afgørelser bindes til
  fortolkningens version.
- **Læsertid.** Flere personer i fælles læsere (`public_person_facts`, koordinat-RPC, biografilæser) måles som anon før
  og efter L5.
- **Placement-ceremonien og medlemskabspromotionen skal skrives om som batch-writere** (S4, S8). Det er større end
  »generalisering« og hører til L1a's og L1b's risiko. De produktionsverificerede veje for Reventlow må ikke ændre adfærd.

## 9. Hvad den samlede vej erstatter

| Før (Reventlow) | Efter (ny slægt) |
|---|---|
| L2 `load_daa.R` (personer, fakta, familier, godser, narrativer) | S5-S10 |
| L3 `post_load_fixup.R` (linjer, rod) | S0 |
| L4 `backfill_slaegtled.R` | S4 |
| E6 adelsnavn-runbook | S7 (kildebundet faktum på linjerne) |
| E7 køn for ingifte, skilsmisse | S7-reglen + skilsmisse-promotion |
| E8 titel ud af navnet | S3 + S7 |
| E9 godser fase 1-2b | S9 |
| E12 henvisningsposter | S10 |
| E15 levende-afledning | S5's dødsgrundlag pr. person |
| K9 datobindinger | S3's datonormalisering |
| 1939-v50-manifestbyggere, cutover via navnefuldførelse | generel manifestbygger, S11-aktivering |

## 10. Færdigbevis for 7b

1. **I prod og publiceret:**
   - Alle 101 personposter og hver ægtefælle er dækket af en oprettelse eller en udtrykkelig disposition.
   - De oprettede personer er synlige for anon med kildehenvisning (B11). De 93 nummererede har en trykt placering.
     Unummererede poster behandles efter §5.5.
   - Kategorierne i mål 2 er dækket, hvor bogen har dem.
2. **Uden loader:**
   - Hver kanonisk række for importen står på skrivelisten og kan spores til batch, fortolkning og record.
   - 0 rækker er skrevet uden om.
3. **Reventlow uberørt:** state-sha før og efter er ens over Reventlows kanoniske rækker *og* over Reventlows
   evidens-, ledger- og publiceringstilstand (placement-ledger, medlemskaber, narrativ-publicering). Undtaget er
   dokumenterede, nye rækker, der peger ind (familiemedlemmer). **Visningscachen er ikke undtaget i almindelighed**
   (Fable fund 7):
   - Kun en opregnet liste over eksisterende personer, som importen peger på, må få ændret cache, og hver ændring
     forklares.
   - Alle andre Reventlow-rækker skal være bit-identiske, også `visning_*`.
   - Det er netop dér, en bivirkning ville vise sig, fx efternavn NULL og karantæne for en person med linjer i to
     slægter (bilag B §5).
   - Beviset køres i hvert kopibevis fra L1a, ikke kun ved L5.
4. **Fortrydelse bevist** i hvert kopibevis fra L1b (rundturen, §6.5), i L5's generalprøve og på en kopi af prod efter L5 og S12:
   - Kæden er fjern S12 → skjul igen → fortryd.
   - Resultatet er state-sha'en fra før L5 over den **reversible datatilstand**: alle tabeller undtagen skelettet og
     klassen `audit`.
   - Skelettet og auditten kontrolleres særskilt: skelettet er uændret bortset fra `slaegt.status='inactive'`, og
     auditten indeholder importens og fortrydelsens poster (Codex runde 2 fund 2).
   - Skelettet står `inactive`.
   - Hver slettet række findes som fuld kopi i audit.
   - En genkørsel derefter genbruger skelettet (personas, placements, struktur) uden remint og giver nye personer med
     identitet v1.
   - En række, der er ændret udefra efter finalize, stopper fortrydelsen.
5. **App:** en Walstorp-person viser »von Walstorp« og ikke »Reventlow« i etiket, brødkrumme og slægtsnavn. Forside,
   register og startkæde er pr. slægt.
   - Slægtskabssøgningen giver for et målt par uden forbindelse i data (en Walstorp og en Reventlow) »Aarbogen viser
     ingen forbindelse«.
   - Søgningen finder kun fælles aner gennem forældre og børn, ikke ægteskaber mellem de søgte (bilag D:74-77; Codex
     fund 12). Den positive prøve er derfor et par med dokumenteret fælles ane. Det kan være gennem et ingift
     ægteskab i kvindelinjen, hvis et sådant måles i L1b. Ellers bruges et par inden for Walstorp.
   - De forventede svar fastlægges på kopien før L5 og står i færdigbeviset.
6. **Læsertid** som anon er under 3 s på de målte læsere.
7. **Gentagelighed:** `ny-udgave-erfaringer.md` har et 7b-afsnit (målt, profil, ny fælles kode, erfaring, tid og
   ceremonier). En tjekliste »ny slægt« nævner kun profiler, vokabular og afgørelser.

## 11. Mine valg (til projektejerens tjek)

1. Forløbet i §5.1: persona (S2b) → fortolkning → placement → oprettelse, med `person_create`, der genbruger
   personaen.
2. `slaegt.status='inactive'` indtil publicering, derefter `historical` (S0). Strukturrækker kan læses via API'et i
   det korte vindue mellem skrivning og publicering (anti-mål, §2).
3. De otte unummererede får nøgler efter den eksisterende `record-<uuid>`-konvention (S1).
4. Navn som almindeligt faktum gennem `fact_create`; cutover via navnefuldførelse erstattes af S11-aktiveringen (S5).
5. Dødsgrundlag: kildebundet år ≤ profilens grænse (default 1906) pr. person (S5).
6. VI-22 oprettes med navnet »NN« ordret; »Gift med NN« skaber ingen person (S5/S6).
7. Vielsesfamilier oprettes af `family_create`, ikke af `relation_person_create` (S6).
8. »Ny person« for en ægtefælle uden kandidat afgøres af en navngiven regel, ikke pr. kort (S6, inden for valg 5.3).
9. Walstorp, Muggele og Revenfeld deler én import (§6.1).
10. Kort og afgørelsesfiler med bogens tekst ligger i den gitignorerede arbejdsmappe; kun hashes og værktøj i repoet
    (§6.5).
11. *(Afgjort af projektejeren 2026-12-02, §5.6.)* Påstandene slettes ved fortrydelse med fuld kopi i audit, også
    efter en publicering, der er skjult igen. Skelettet bliver stående. Undtagelsen fra invariant 1 skrives i
    decisions sammen med godkendelsen.
12. Placement-ceremonien og medlemskabspromotionen skrives om som importafgrænsede batch-writere (S4, S8).
13. S12 (hændelser, billeder) er et eget skridt efter publiceringen med egne fortrydelser; de tre skjulte billeder
    genbruges (S12).
14. Forventede svar i slægtskabssøgningen fastlægges på kopien (§10.5).
15. `adelsnavn` promoveres i S7 på hver ny linje, ikke skrevet i S0 (S0, S7).
16. Slægtsnarrativet er privat indtil S11. Rækker, der bliver synlige gennem en allerede offentlig person, skrives
    først i S11 (S8, S10, S11).
17. Mutable projektioner er en lukket liste (§6.2 regel 1).

**Efter Fables designreview (2026-12-02):**

18. Afgørelsespakke med stabile nøgler; L5 afspiller og kalder ingen model (§6.1b).
19. Status `delvist skrevet`; fortrydelsen virker på enhver mængde finaliserede batches (§6.1).
20. Rundturen skriv → aktivér → skjul → fortryd → genkør i hvert kopibevis fra L1b (§6.5).
21. Kernefakta (navn, fødsel, død, køn) i L1b; én navnevej også for ægtefæller (S5, S6, S7a).
22. Kandidatgate også for hovedpersoner; dubletter inden for importen findes ved klyngning af personas før oprettelsen (S5, S6, kørselsrækkefølgen).
23. Sletning strengt efter skrivelistens nøgler med optælling; katalog over polymorfe referencer (§6.2).
24. Visningscachen er kun undtaget for en opregnet liste (§10.3).
25. Web med slægtsfilter i prod før L5, prøvet i tre tilstande (§6.5).
26. Audittabellen på personsletningens inventar uden klientgrants (§6.2 pkt. 5).
27. L0 smallere; L1 delt i L1a og L1b; fortrydelsen færdiggøres i L1b (§6.5).
28. Udskudte rækker: kun en stopregel, indtil en måling kræver mekanismen (S8).
29. Billeder kobles i Redaktionen; billedværktøjet med udgavenavn bliver liggende til en slægt med billedsektion (S12).

**Fravalgt fra Fables forenklinger:** at gøre adelsnavnet til en deterministisk, profildeklareret påstand. Det ville
springe fortolkningsgaten over. `slaegt_tekst` gennem S2/S3 holder kæden intakt, og Codex runde 3 har godkendt den.

## 12. Overladt til bygherren

- Navne på tabeller, writere og funktioner (arbejdsnavnene ovenfor er forslag).
- Om `red_reverse_reimport` udvides eller erstattes.
- Om noterne s. 400-401 bindes som narrativnote eller kildeoccurrence.
- Opdeling af leverancerne i PR'er og planer, inden for rækkefølgen i §6.5.
