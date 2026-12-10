# Steder: navneformer, sammenlægning og flytning af fakta (#602, steder fase 3) — design

Dato: 2026-12-10. Udkast. Bygger på steder fase 1 (»Brugt af«, `red_sted_brug`, `docs/database-current-state.md` §92) og
fase 2 (prøvearket, projektejerens godkendelse af 328/328 forslag 10/12; arket ligger uden for repoet, fordi det rummer
bogens ordlyd pr. faktum). Planen: `~/.claude/plans/…284b91db….md` fase 3.

Reviewbudget: 1 Codex-runde på denne spec + 1 på diff'en; Opus afvejer fundene; +1 runde kun ved HØJ.
*Brugt 10/12:* runde 1 NO-GO (11 fund), runde 2 (lukning) 4 lukket, 7 delvist, 3 nye; runde 3 (projektejerens ja til
ekstra runder) 6 af 10 lukket, rest delvist på smallere punkter + 1 HØJ om låsens indgang. Alt er indarbejdet; flere
spec-runder stoppes efter stopreglen (faldende alvor), og diff-reviewet i implementeringen efterprøver reglerne.

## Roadmap-kobling (adgangskravene i `roadmap.md`)

1. **Mål:** #602 kortredaktøren (sideløbende spor med egne beslutninger 2026-12-07); leverer samtidig opslagsgrundlaget,
   som 7b's S9 (`lookup_resolve`, L3) skal slå op i (spec 2026-12-01 §S9: »opslag på **alle** gemte navneformer«).
2. **Værdikædeled:** opslagsposter (steder) — identitetsafklaring af stedsangivelser.
3. **Leverancetype:** generel (ingen udgaveprofil, ingen editionsnavngiven overflade).
4. **Værdi:** redaktøren kan rydde op i 1.077 steder (31 dubletgrupper, 21 relative henvisninger, mange navne med
   kreds/herred/adresse i navnet) uden udvikler; læseren ser ét sted pr. kirke/by på kortet og i livsrejsen, med bogens
   detalje bevaret.
5. **Færdigbevis:** writerne i prod (§-afsnit), fortryd-test pr. writer grøn, og fase 4's kørsel af de godkendte forslag
   på en prod-kopi med grøn `db-verify` før prod.
6. **Erstatter:** loaderens »ét sted pr. rå streng« og manuelle SQL-rettelser af `place`.

## Hvorfor

Loaderen oprettede ét `place` pr. rå stedstreng. Prod 10/12: 1.077 steder. Kirker findes både som kirken og som
»koret i …«, »Det Kielmannseckske Gravkapel i …«, »gravkrypt i …«; byer som »Kbhvn.«, »i Kbhvn.«, »Kbhvn. (S)«; sogne
med kreds i navnet. Projektejeren har godkendt 328 forslag (fase 2) og valgt princippet **»kirken er stedet«**: alle
kirkedele lægges sammen med kirken, slægtsgravsteder med kirkegården, og bogens detalje bevares pr. faktum.

**Hvad læseren ser i dag (målt 10/12).** Faktumlinjen (`public_person_facts`) viser `vaerdi_tekst`/`date_raw` og ingen
stedkolonne; for de fleste begravelser er det kun datoen (»bisat 29. juni s.å.«), men enkelte fakta har stedets ordlyd i
`vaerdi_tekst` (fx fakta 2171 »Det Holsteinske Kapel i Ørslev Kirke«), og dem ændrer sammenlægningen ikke.
`citation_label` er kun en sidehenvisning. Stedets *navn* når læseren gennem kortet og livsrejsen
(`packages/core/src/buildGeo.ts` → `geoSelectors.lifeJourney`; web `PersonSide.tsx` »Livsrejse«, mobil
`app/person/[id].tsx`), og kun når stedet har en effektiv koordinat (17 af de 23 kirke-/kirkegårdsmål har punkt).
Efter en sammenlægning ville livsrejsen vise »Slesvig Domkirke« uden »koret«. Derfor skal detaljen gemmes et sted, der
overlever sammenlægningen. (Øvrige læsere — `DetailPanel.tsx`, `Folgesvend.tsx`, mobilens skærme — gennemgås i planen.)

## Projektejerens valg (10/12)

- **Detaljen vises i livsrejsen og på kortet**, ikke i faktumlinjen. *Præcisering efter Codex-review, bekræftet af
  projektejeren 10/12:* detaljen står ved begivenheden (»Slesvig Domkirke (koret)«), mens kortpunktet selv
  hedder kirken, se »Læsning«. For kirker uden koordinat ses den først, når kirken placeres.
- **Detaljen bor på navneformen**, ikke som kolonne på `fact`. `fact` har en bevidst regel om ingen ekstra kolonner
  (`schema.sql` ved `CREATE TABLE fact`, invariant 2).
- **Huse og palæer får ingen adresse i navnet**; byen er forælder, adressen læses i konteksten (»Brugt af«).
- **#332/#334** (to »Reventlowske palæer« under København): uafklaret, begge beholdes (issue #686).

## Ikke-mål

- **Sted i faktumlinjen** (»Bisat 29. juni 1700 · Slesvig Domkirke (koret)«): issue #687, efter fase 4, så læseren ikke
  ser rå stednavne. Genbruger detaljen herfra og en regel mod gentagelse (mønster `staarITeksten`).
- Geokodning (spor 2/#659), opdeling af »flere steder«-fakta, og faktumopgaverne i #686.

## Invariant 1 (decisions-linje)

At flytte et faktums `sted_id` — ved sammenlægning eller flytning — er **identitetsafklaring af en opslagspost**, ikke en
ny påstand: påstanden (kildens udsagn) og citatet er uændrede; kun hvilket `place` stedsangivelsen peger på, afklares.
Bogens ordlyd bevares i citatet og som navneform (med detalje). Ændringen står i et ændringssæt og kan fortrydes.

## Vokabular

- **`relativ_henvisning` tilføjes til `place_type`** (findes ikke i dag; `trg_place_domaene` ville afvise fase 2's
  forslag). Steder af typen kan ikke være forælder, sammenlægges eller få navneform; deres fakta flyttes pr. faktum.
  Et relativt sted, hvis fakta alle er flyttet, slettes af `red_flyt_fakta_sted` i samme kald; uafklarede bliver stående.
  `trg_place_domaene` udvides: et barn kan ikke få en relativ forælder, og et sted med børn eller navneformer kan ikke
  skifte til relativ type. Verify-enheden `kort-spor2-koordinater` (6) har den præcise kodeliste og opdateres i samme
  blok (`db-verify.sql` ved »(6) vokabularet«).
- **Relative ordlyde bliver aldrig navneformer** (»Sankt Petri Kirke s.st.«, »smst. (Altenhof)«): de betyder kun noget
  i ét faktums sammenhæng, og som navneform ville S9 binde dem globalt. `red_flyt_fakta_sted` afviser en `p_navneform`,
  der indeholder en relativ markør (`s.st.`, `smst.`, `s.m.`, `s.å.`, samme mønster som loaderens), og en detalje
  kobles da via en navneform bygget af den ikke-relative del eller slet ikke.

## Datamodel

### `place_navneform` — stedets kendte navneformer

| Kolonne | Type | Betydning |
|---|---|---|
| `id` | bigint identity PK | |
| `place_id` | bigint NOT NULL → `place(id)` ON DELETE **RESTRICT** | stedet formen betegner |
| `navneform` | text NOT NULL | bogens/kildens ordlyd, fx »koret i Slesvig Domkirke« |
| `detalje` | text NULL | kort præcisering ud over stedet, fx »koret«, »Det Kielmannseckske Gravkapel« |
| `oprindelse` | text NOT NULL CHECK IN (`import`, `redaktion`) | |
| `opslag` | boolean NOT NULL DEFAULT true | må S9 binde på formen? `false` for prosa og flerstedsnavne (»i Kbhvn., hjemmeviet (Forlovere: …)«, »Kiel og Det Reventlowske Kapel i …«), der kun er gemt for at bære en detalje eller ordlyd |

- **Unik pr. (`place_id`, normaliseret form)**, ikke globalt: godkendte steder deler navn (Sandby Sogn 433/435,
  Bornhöved Sogn 399/415, Gottesgabe ×3). Normalisering: `lower`, blød bindestreg/linjeskift fjernet, mellemrum
  sammenpresset, `btrim`; én ny implementering i `private` (`stedform_norm`). **`sted_kerneord` genbruges ikke:** den er
  bevidst tabsgivende (fjerner præposition og skærer ved første komma/semikolon/parentes, så »Sandby S., Tybjerg H.« og
  »Sandby S., Lolland Sønder H.« bliver ens) — rigtig til tekstopslag, forkert til unikhed.
- **Ingen backfill (Codex-review 10/12, fund 1).** Stedets aktuelle navn er `place.navn`; tabellen rummer kun
  *alternative* former (gamle navne, sammenlagte steders navne). En backfill med `detalje NULL` ville få sammenlægningen
  af »koret i Slesvig Domkirke« til at finde en eksisterende form uden detalje og springe »koret« over.
- **RESTRICT, ikke CASCADE:** et sted med navneformer kan ikke slettes, før formerne er flyttet eller slettet af en
  writer (logget). Ellers kunne fortryd af et ældre sted-`INSERT` kaskadeslette senere navneformer uden divergens
  (fund 3); med RESTRICT fejler den inverse DELETE i stedet.
- **Detaljekonflikt:** findes formen allerede på målet med en *anden* detalje, afviser writeren
  (`PLACE_DETALJE_KONFLIKT`); samme eller tom detalje på den ene side → den udfyldte bruges, **men kun når den
  tomme forms eneste koblinger er dem, kaldet selv (om)kobler**. Har formen andre koblinger, afvises udfyldningen
  (`PLACE_DETALJE_KONFLIKT`), så en detalje skrevet ved ét faktum aldrig bliver synlig via et andet (Codex-review
  PR 1, runde 2; G5 nedenfor er den egentlige grænse). `opslag = false` vinder, når to former med samme tekst samles. **Detaljen skal stå i navneformens egen ordlyd**
  (normaliseret delstreng, `PLACE_DETALJE_UDENFOR_ORDLYD`; en detalje, der normaliseres til tom tekst, afvises med `PLACE_DETALJE_TOM`; trigger på `place_navneform`), og **formens
  tekst er låst, så længe et faktum er koblet til den** (`PLACE_NAVNEFORM_LAAST`). Garantien er dermed, at en
  detaljes indhold altid er en del af formens egen tekst. En detalje kan godt vises ved flere fakta via en delt
  form; det er ikke en læk, fordi koblingen er en writer-kontrakt: et faktum kobles kun til en form med tekst, der
  hører til faktummet (redaktørens tekst til netop det faktum, faktummets eget, offentlige stednavn, eller dets
  egen tidligere kobling ved fortryd). En ny writer, der kobler ved opslag, skal overholde samme kontrakt
  (Codex-review PR 1, runde 3; Opus-kontrol). Fase 4 og 7b-importen tørtester hver detalje mod formens tekst.
- 7b S9 slår op på normaliseret form i `place.navn` (`type IS DISTINCT FROM 'relativ_henvisning'`, så steder med
  NULL-type tæller med) ∪
  `place_navneform.navneform WHERE opslag` på tværs af steder — samme bindingsregel på begge grene: ét sted → bind; flere steder → redaktørkø (som spec §S9). Nye og omdøbte navne er dermed søgbare uden ekstra skrivning.
- **Læsning for redaktøren:** kolonne-grants skjuler `navneform`-teksten for klienterne (se Læseadgang), så
  StedDetaljes liste over navneformer læses gennem en navngiven definer-funktion `red_sted_navneformer(p_place_id)`
  (kræver `redaktion`, på de tre lister), samme mønster som `red_sted_brug`. S9 læser tabellen direkte i importens
  definer-kontekst.

### `fact_stedform` — hvilken navneform et faktum blev angivet med

| Kolonne | Type | Betydning |
|---|---|---|
| `fact_id` | bigint PK → `fact(id)` ON DELETE CASCADE | |
| `navneform_id` | bigint NOT NULL → `place_navneform(id)` | |

- Invariant (trigger, udskudt til commit): navneformens `place_id` = faktummets `sted_id`. Flyttes et faktum uden ny
  form, slettes koblingen af writeren i samme transaktion.
- Kun fakta, hvis stedsangivelse afviger fra stedets navn, får en række (de sammenlagte og flyttede). Ingen backfill.
- **Læsning:** detaljen hører til **begivenheden**, ikke punktet (fund 11): mobilkortet grupperer efter `placeId` og
  beholder første navn (`mobile/src/data/kort.ts`), og to personer kan ligge i hver sin del af samme kirke. Punktet og
  søgningen bruger fortsat kirkens kanoniske navn; livsrejsens linje og punktets begivenhedsliste viser
  »Slesvig Domkirke (koret)«. Mobilens personfokus og begivenhedsliste afduplikerer i dag uden faktum-id
  (`mobile/src/data/kortSoegning.ts`, `kort.ts`). `fact_id` bæres gennem personfokus, men den viste liste samler
  fortsat begivenheder, hvor type, dato, deltagere **og vist sted inkl. detalje** er ens (fx samme vielse fra to
  udgaver); kun forskellig detalje holder dem adskilt. Den eksisterende test for samme partnersæt
  (`mobile/src/data/__tests__/kort.test.ts`) bevares; nyt tilfælde: samme vielse, forskellige detaljer. `buildGeo` får `fact_id → detalje` som felt på begivenheden. Test: to forskellige
  detaljer + ét faktum uden detalje ved samme kirke, og en lånt (forælder-)koordinat, i begge klienter.

### Fælles for begge tabeller

- Klassificeres i `private.creation_import_tabelklasse()`, får `trg_creation_import` + TRUNCATE-vagten (CLAUDE.md,
  7b L0). Ingen afledte kolonner.
- Versioneres (`version_pk_registry`, `pk_cols={id}` / `{fact_id}`, ingen `skip_cols`) og fortrydes med ændringssættet.
- **Læseadgang (konkret kontrakt, fund 5):** view `public.fact_steddetalje(fact_id, detalje)` med
  `security_invoker = true` (repoets mønster, `schema.sql` ved `security_invoker`), = `fact_stedform` ⋈
  `place_navneform` `WHERE detalje IS NOT NULL`. Grundtabellerne får RLS-politikker for anon/authenticated:
  `fact_stedform` — `EXISTS (SELECT 1 FROM fact f WHERE f.id = fact_id)` (policy-underforespørgsler er selv underlagt
  `fact`'s RLS, så tomme/skjulte familier følger med); `place_navneform` — kun rækker, der er koblet til et synligt
  faktum (samme `EXISTS` gennem `fact_stedform`). Deployblokken **tilbagekalder først tabelniveauets `SELECT`** på
  begge grundtabeller fra anon/authenticated (prod giver nye public-tabeller standard-SELECT), og giver derefter
  kolonne-grants: kun `fact_id`, `navneform_id`, `id`, `detalje` (ikke `navneform`-teksten). Test: direkte REST-læsning
  af `place_navneform?select=navneform` som anon og medlem afvises. Klienterne henter i bidder à 200 faktum-id'er (`in.(…)`), samme mønster som
  `geoDatoer.ts` i web og mobil; ingen ubegrænset scanning. Ny anon-læsning → decisions-linje; test som anon og medlem
  med offentlige, levende, private og blandede familier over flere bidder.
- **Nyt FK-barn af `fact` (fund 6):** `fact_stedform.fact_id` skal ind i personsletningens inventar, preview, purgeplan
  og historikklassifikation (`schema.sql` omkring `red_slet_person_helt`s kontrakter), så et versionssnapshot, der
  forbinder et slettet faktum med en navneform, også purges — også for familiers fakta og tidligere sletninger.
  `red_slet_oplysning` bevarer faktumslottet og derfor koblingen. Navneform og detalje er **steddata** (beskriver
  stedet, aldrig personen); UI'et siger det, og fase 4 tæller 0 levende blandt de koblede fakta. Test: purge efter
  oprettelse, flytning og fortrydelse af en kobling.
- **Deployvagter (fund 9):** `place_navneform.place_id` er en fjerde FK til `place`; FK-inventaret i
  `kort-spor2-koordinater` og `tests/sql/test-kort-spor2-henvisninger.sql` udvides, og `place_henvisninger()` tæller
  den (så `trg_place_slet_i_brug` ser formerne). `test-steder-kontekst-upgrade.sh` kræver i dag, at blokken
  `steder-kontekst` står sidst; den ændres til at skære sin blok ud ved markørerne uden krav om at være sidst. Begge nye
  tabeller får 7b-klasse, `trg_creation_import`, TRUNCATE-vagt og versionstrigger i selve den deployede blok.

## Writere

Alle: `current_rolle()='redaktion'`, `pg_advisory_xact_lock_shared('daa-fortryd-slet')`, afvis 7b-låste rækker
(`private.kortred_7b_aaben`, for hele det sæt af rækker kaldet skriver eller sletter, inkl. `fact_stedform`'s PK
`{fact_id}` og `place_navneform`'s `{id}`), ét ændringssæt pr. kald (operation `steder`), på de **tre lister**
(`db-rls.sql`, `db-verify.sql`, ACL-blokken i `db-migrations.sql`).

**Generel regel: stedstrukturen skrives serielt (Codex-runde 2, fund 4/8/N1).** Hver vej, der opretter, omdøber,
flytter eller sletter et sted, eller ændrer `parent_id`/`type` — de fire nye writere, `private.opret_godssted` og
`private.saet_stedkoordinat` (ændrer `type`; kortredaktørens writere går gennem den), og 7b's oprettelse af steder i
S9 — er dækket af **eksklusivt** `pg_advisory_xact_lock(hashtextextended('daa-steder-struktur',0))`. *Målt i
`schema.sql` 10/12:* de to private funktioner er de eneste direkte skriveveje til `place`; derudover skriver fortryd
(`red_fortryd_change_set`, også 7b-fortryd) `place` dynamisk via versionsregisteret, og resten er loaderen (frosset)
og engangsrettelser i migrationsblokke.

**Låsen tages ved indgangen, ikke i hjælperne (Codex-runde 3, HØJ).** Tages den inde i `saet_stedkoordinat`/
`opret_godssted`, kan kortredaktøren holde stedrækken og vente på strukturlåsen, mens en sammenlægning holder
strukturlåsen og venter på rækken. Fast rækkefølge ved **alle indgange** (klientkaldbare `red_*`-RPC'er, kortets
writere, gods-RPC'en, kortceremoniens og fase 4's runnere, 7b's S9): `daa-fortryd-slet` (delt; eksklusiv i fortryd,
efter narrativkontraktlåsen som i dag) → `daa-steder-struktur` (eksklusiv) → tabel- og rækkelåse. Fortryd tager
strukturlåsen, når sættet rører `place`, `place_navneform` eller `fact_stedform`. En runner tager begge advisory-låse i
den rækkefølge før første RPC-kald, og RPC'erne genbruger dem (advisory-låse er re-entrante i samme transaktion).
Hjælperne **asserter** blot, at strukturlåsen holdes (`pg_locks` for egen backend), og fejler ellers. Verify-kontrol:
hver funktion, der skriver `place` (statisk tekst) eller kalder hjælperne, tager låsen eller er en hjælper med assert;
fortryds dynamiske DML dækkes af en SQL-test.

Dermed kan to
strukturændringer ikke krydse hinanden: ingen deadlock mellem sammenlægning og `opret_godssted` uanset rækkeorden,
ingen ny barn-række ind i et sted under sammenlægning, og ingen to samtidige oprettelser/omdøbninger, der begge finder
nul kandidater med samme navn. Rækkelåsene i id-orden beholdes for kollisioner med *andre* writere (fakta, godser).
Konflikten er lille: én redaktør og fase 4-runneren, der ikke kører samtidig. Reglen erstatter den foreslåede
`FOR KEY SHARE`-lås i `trg_place_domaene` (som kunne deadlocke med `opret_godssted`).

**`fact_stedform`-invarianten** (navneformens `place_id` = faktummets `sted_id`) håndhæves af en udskudt
constraint-trigger på alle tre skriveveje: `fact` (ændring af `sted_id`), `place_navneform` (ændring af `place_id`) og
`fact_stedform` (insert/update). En trigger på `place_navneform` (insert/update af `place_id`/`navneform`) håndhæver
desuden, at stedet ikke er `relativ_henvisning`, og at formen ikke rummer en relativ markør — så reglen gælder også ved
indirekte skrivning (flytning ved sammenlægning, fortryd).

**Dubletkontrol under låsen:** `red_ret_sted` afviser en omdøbning/flytning, der giver samme normaliserede navn +
forælder + type som et eksisterende sted (`PLACE_DUBLET`, med id; redaktøren bruger sammenlægning).
`opret_godssted` får samme kandidatkontrol, før den indsætter: uden `p_place_id` afvises en dublet (`PLACE_DUBLET`),
så `red_placer_gods` aldrig overskriver et eksisterende steds punkt eller QID; eksplicit genbrug via `p_place_id` er
uændret (plan-review 10/12).

**7b-tjekket** (`private.kortred_7b_aaben`) matcher i dag kun `{"id": …}`; det udvides til tabellens rigtige PK som
JSONB (`{fact_id}` for `fact_stedform`), og et nyt barn eller en ny kobling til en importeret række, hvis
importvindue er åbent, afvises (det ville blokere 7b-fortryd).

**Kendt rest:** polymorfe henvisninger til et sted (inkl. medlemsforslag i `suggestion`), der oprettes af andre
writere *samtidig* med en sammenlægning og committer efter den, kan blive døde. Vagten ved commit fanger alt, der er
committet før. Samme rest gælder enhver stedsletning i dag; det kræver samtidige skrivere og løses med R37B-6.

| Writer | Gør | Afviser |
|---|---|---|
| `red_ret_sted(p_id, p_navn, p_type, p_parent_id)` | Omdøb/type/forælder. Det gamle navn gemmes som navneform (`redaktion`), hvis det ikke findes, **medmindre** stedet er eller bliver `relativ_henvisning`, eller det gamle navn er NULL/blankt (så gemmes intet). Skift *til* relativ type afvises, hvis stedet har børn eller navneformer. Samme regel i `red_sammenlaeg_sted` trin 2: NULL/blankt kildenavn → ingen navneform. | cyklus (eksisterende trigger), `relativ_henvisning` som forælder, tomt navn |
| `red_opret_sted(p_navn, p_type, p_parent_id)` | Opretter; **findes et sted med samme normaliserede navn under samme forælder og samme type, returneres det** (`{id, ny:false}`) i stedet for en dublet. Serialiseret med en transaktionslås på (forælder, normaliseret navn), så to samtidige kald ikke begge finder nul. Generaliserer `opret_godssted`. | ugyldig type; samme navn+forælder men anden type (`PLACE_TYPE_KONFLIKT`); flere eksisterende kandidater |
| `red_sammenlaeg_sted(p_fra, p_til, p_detalje text DEFAULT NULL, p_opslag boolean DEFAULT true)` | Se nedenfor. `p_opslag` sættes på den navneform, `p_fra`'s navn bliver til. | samme sted, et af dem `relativ_henvisning`, `p_til` er efterkommer af `p_fra`, 7b-lås |
| `red_flyt_fakta_sted(p_fact_ids bigint[], p_til, p_navneform text DEFAULT NULL, p_detalje text DEFAULT NULL)` | Flytter fakta (fx s.st. pr. faktum, »flere steder«). Med `p_navneform`: opret/genbrug navneform på `p_til` og kobl fakta til den. | `cardinality > 200`, mål `relativ_henvisning`, ukendte fakta-id'er |

### `red_sammenlaeg_sted` i detaljer

Mønster: `red_sammenlaeg_estate` (låserækkefølge efter id, forud-tjek med fejlkoder, ét ændringssæt).

**Hvad writeren rører — og hvad den afviser (Codex fund 2–3, målt i prod 10/12).** For de 119 steder, fase 4
sletter, er der **0** rækker i alle polymorfe par i `private.place_henvisning_par()` (fact/relation/assertion/
conclusion/note/narrative/story/haendelse/suggestion/text_mention) og **0** `[[place:…]]`-mærker i hele `story` og
`entity_description`; der er 207 `fact.sted_id`, 9 `estate.sted_id`, 1 `estate.godssted_id` og 5 børn. Writeren
omhænger derfor **kun** de versionerede FK'er og `parent_id`, og **afviser** (`PLACE_HAR_HENVISNINGER`, med listen fra
`place_henvisninger()`), hvis `p_fra` har en polymorf henvisning eller et mærke. Mærker i `narrative.tekst`/`note.indhold` findes via det afledte
indeks `text_mention` (som `place_henvisninger()` i forvejen gør); mærker i `story`/`entity_description` scannes i
kildeteksten. *Målt 10/12:* 0 `[[place:`-mærker i nuværende `story`, `entity_description`, `narrative` og `note` og 0
i alle `change_event`-snapshots af de fire tabeller. Generisk omhængning ville ændre
uforanderlige påstande (`assertion.objekt_id`), ramme konklusionernes unikhed, ikke kunne fortrydes for uversionerede
`suggestion`/`haendelse.subjekt_id` (skip_col) og ændre attesterede teksthashes; den slags afklares af redaktøren
først. Det er en regel, ikke en mangel: opstår behovet, får hver reference sin egen writer.

1. **Låserækkefølge** (fund 4; samme orden som `opret_godssted`, der låser gods før sted, `schema.sql` ved
   `opret_godssted`): fortryd/slet-låsen delt → `estate`-rækker med `sted_id`/`godssted_id` = `p_fra` `FOR NO KEY
   UPDATE` i id-orden → **ét samlet sæt `place`-rækker** (`p_fra`, `p_til` og `p_fra`'s børn) `FOR UPDATE` i id-orden
   (børn er også `place`-rækker; to gennemløb ville give en anden orden end en samtidig writer) → `p_fra`'s fakta
   `FOR NO KEY UPDATE`. 7b-tjekket gælder hele det låste sæt.
2. `p_fra`'s navneformer flyttes til `p_til` (`place_id` opdateres; deres koblinger følger med uændret). Sammenfaldende
   normaliseret form på målet → koblingerne flyttes til målets form; modstridende detaljer → `PLACE_DETALJE_KONFLIKT`.
   `p_fra`'s eget navn bliver en ny navneform på målet med `detalje = p_detalje` (findes den, gælder konfliktreglen).
   Er `p_fra.navn` NULL eller blankt, oprettes ingen form; er `p_detalje` samtidig udfyldt, afvises kaldet
   (`PLACE_DETALJE_UDEN_FORM`), fordi detaljen ikke har noget at hænge på.
3. Fakta med `sted_id = p_fra` får `sted_id = p_til`. Fakta **uden** kobling får en `fact_stedform`-række til
   `p_fra`'s navneform, når den har en detalje (»Kbhvn.« → København behøver ingen); fakta, der allerede er koblet
   (fra en tidligere sammenlægning), beholder deres egen form og detalje.
4. Øvrige henvisninger: `estate.sted_id`, `estate.godssted_id` (respekterer `trg_estate_godssted`: et område kan ikke
   være godssted → fejl) og `place.parent_id` (børn får ny forælder; cyklus afvises af den eksisterende trigger).
5. **Koordinat og QID — writeren overtager aldrig** (beslutningerne 2026-12-07: koordinater skrives kun gennem spor 2's
   kerne; et QID forsvinder aldrig som bivirkning). `p_til` beholder sine. Har `p_fra` et punkt eller QID, som `p_til`
   mangler, **afvises** sammenlægningen (`PLACE_PLACER_MAAL_FOERST`): redaktøren placerer målet først. Har begge
   forskellige QID'er, afvises den (`PLACE_QID_KONFLIKT`). Har begge forskellige punkter, beholdes `p_til`'s, og svaret
   melder afstanden. *Målt 10/12 på de 106 godkendte par:* 0 QID-konflikter, 0 tilfælde hvor punkt eller QID skulle
   overtages, 11 punktforskelle, alle ≤ 0,3 km. Afvisningsreglen rammer altså ingen af fase 4's par, og overtagelse
   bygges ikke. `wikidata_qid` er ikke unik (15 QID'er deles af flere steder, intet unikt indeks); sammenlægningen
   reducerer dem.
6. `p_fra` slettes; `trg_place_slet_i_brug` (udskudt) bevidner ved commit, at intet peger på det mere. **Bløde
   referencer:** `parent_id` har ingen FK; et nyt barn kan kun skrives af en stedstruktur-writer, som venter på
   strukturlåsen, og `trg_place_domaene` afviser derefter en forælder, der ikke findes. For polymorfe henvisninger, der
   oprettes efter afvisningstjekket, er der ingen rækkelås; vagten ved commit fanger dem, der er committet før, og
   resten er **kendt rest** — den samme som for enhver stedsletning i dag, og den kan ikke ske med én redaktør
   (CLAUDE.md, R37B-6).
7. Svar: `{flyttet_fakta, flyttet_godser, flyttet_boern, flyttet_maerker, navneformer, koordinat}`.

Gamle sted-id'er i URL'er: en søgning i `web/src` fandt ingen `/sted/:id`-rute; mobil og deep links tjekkes i planen.

**Fortryd efter sletning (målt 10/12).** Fase 4 sletter 119 steder (106 sammenlægninger + 13 helt afklarede relative).
Ældre ændringssæt med snapshots af dem: `place` 44 hændelser i 43 sæt (`kort_spor2` INSERT 4 / UPDATE 30,
`kortredaktoer` UPDATE 10), `estate` 17 (`kort_spor2` 9, `red_saet_estate` 8), `fact` 0. Fortrydes et sådant sæt
bagefter, ser `red_fortryd_change_set`'s divergenstjek, at rækken er væk eller peger andetsteds, og afviser
(»nyere ændring rører …, brug force«). Standarden er altså sikker: intet sted genopstår stille. Med `force` ville en
UPDATE-inverse kunne genskabe et slettet sted; det dokumenteres i runbooken og testes (fortryd af et ældre
`kort_spor2`-sæt efter sammenlægning → afvist uden force). Fortrydelse af selve sammenlægningen er trofast, fordi
writeren kun rører versionerede rækker (`place`, `fact`, `estate`, `place_navneform`, `fact_stedform`) — ingen
uversionerede tabeller og ingen tekstmærker (se afvisningsreglen ovenfor). **Døde stedmærker ved fortryd:** fortryd af
et ældre `story`-sæt kan genskabe et `[[place:A]]`-mærke, efter at A er slettet; `red_fortryd_change_set`s linkvagt
(D-9) tjekker i dag kun `person`, `family` og `media`. Den udvides med `place` i samme blok (0 forekomster i dag, men
latent er ikke harmløst). Tilsvarende kan en inverse genskabe en række med `…_type='place'` i et polymorft par (fx en
slettet `story` om et nu slettet sted); efter alle inverser tjekker fortryd derfor, for hver genskabt/ændret række i
et par fra `private.place_henvisning_par()` med type `place`, at stedet findes (`FORTRYD_DOED_LINK: place …`), og
tilsvarende for `fact.sted_id`/`estate.sted_id`/`godssted_id`, hvis FK'en ikke allerede afviser det. Testforløb: backfill-fri sammenlægning →
ny sammenlægning med anden detalje (afvist) → fortryd af den første; fortryd af et ældre sted-`INSERT` efter at stedet
har fået navneformer (FK RESTRICT → afvist); samtidig `opret_godssted` og sammenlægning i to sessioner (ingen 40P01).

**Kendt rest fra #602:** `red_sammenlaeg_estate` tager ikke `godssted_id` med (decisions, kortvisning spor 2). Løses i
samme PR, da `red_sammenlaeg_sted` alligevel omhænger `estate.godssted_id`.

## UI (StedDetalje i Redaktion → Steder)

- Omdøb / type / forælder (`red_ret_sted`), med teksten »Det gamle navn gemmes som navneform«.
- »Læg sammen med …«: `StedSoeg.tsx` som målvælger, begge steders »Brugt af« side om side, valgfrit felt »Detalje (vises
  på personen)« forudfyldt med den del af navnet, der ikke er målets navn. Teksten siger: bogens ordlyd bevares, og
  sammenlægningen kan fortrydes.
- Afkrydsning pr. faktum i »Brugt af« + »Flyt valgte til …« (`red_flyt_fakta_sted`).
- Navneformer vises som en liste under stedet.

## Fase 4 — kørsel af de godkendte forslag (designkrav, bygges efter fase 3)

Runneren læser `afgoerelser-…-v2.json` (hash-bundet) + `samlet.json` (detaljer) og kalder writerne som redaktør.
Mønster: kortceremonien `tools/kort-wikidata/runbook.py` (låst genkontrol, sætgrænser, nulstil `app.change_set_id`
pr. klynge) — fund 7–8:

- **Opløst plan først:** den tørre kørsel producerer én planfil med eksplicitte id'er for alle *eksisterende* mål og
  forældre og **stabile nøgler** for nye steder (fx `ny:Plön Kreis|amt|∅`), som runneren i transaktionen opløser til
  `red_opret_sted`'s retur-id og bruger videre; kortlægningen nøgle → id står i kvitteringen. Planen rummer endelige
  forældre, rækkefølge og et før-billede: sted-id, navn, type, forælder og **de konkrete faktum-id'er med deres
  synlighed** — resultatet af `entitet_offentlig` for faktummets subjekt (den samme gate som RLS, `db-rls.sql`),
  ikke kun `levende`/`privat` — pr. berørt sted. Under kørslen holdes subjekternes rækker låst til commit.
  Godkendelsen hash-binder **begge** inputfiler og planfilen.
- **Genkontrol under lås:** før første skrivning i hver klynge tages strukturlåsen, rækkerne låses, og før-billedet
  sammenlignes række for række; afviger det (et faktum er flyttet ind eller ud, synlighed ændret), stopper runneren
  uden at skrive den klynge.
- **Atomisk pr. klynge, eget ændringssæt pr. afgørelse:** `app.change_set_id` nulstilles, og et nyt, tomt sæt bevises
  før hver afgørelse (som kortceremonien). Genkørsel er idempotent (udført klynge genkendes på eftertilstanden). Før
  commit verificeres klyngens skrivesæt som **eksakt lighed** med planen (ingen ekstra og ingen manglende rækker i
  `change_event`); efter kørslen alle 328
  afgørelser mod planens eftertilstand.
- **Grafvalidering i planen:** ingen cykler, ingen mål der selv slettes senere, ingen forælder der omdøbes eller slettes
  af en senere afgørelse uden at planen har taget højde for det; flertydige kandidater → stop.

Faste opløsningsregler i planen, vist i den tørre kørsel og godkendt **én gang** før skrivning:

1. **Nye steder:** samme normaliserede navn + forælder + type = ét sted (`red_opret_sted` returnerer det eksisterende;
   samme navn og forælder med anden type → stop). Et nyt
   sted, hvis navn et omdøbt eksisterende sted får (fx »Rendsborg-Egernførde Kreis« / #404), bindes til det.
2. **Forælder kun med navn** (#755 »Kiel«, #357 »Møgeltønder«) slås op; entydigt → bind, ellers stop.
3. **Sammenlægningskæder** (377 → 12 → 23; #854's mål 768 → 193) følges til endemålet; kørselsrækkefølgen er
   topologisk, og hver kædekilde beholder sin egen navneform og detalje (regel 3 i sammenlægningen).
4. **`behold` med andet `rent_navn`** (#73) behandles som omdøbning, vist særskilt.
4b. **`p_opslag = false`** for sammenlægninger, hvis kildenavn er prosa eller rummer flere steder (fx #846, #84, #69,
   #839 og alle med en »flere steder«-opgave); listen står i planfilen og godkendes med den.
5. **`tjek_idnavn.py`** og en levende-tælling (0) kører før den tørre kørsel.

## Test

- SQL: pr. writer positiv sti, hver fejlkode, fortryd (ændringssættet tilbage til før-billedet inkl. navneformer og
  koblinger), 7b-lås, `trg_place_slet_i_brug`, og `fact_stedform`-invarianten.
- Fortryd- og samtidighedsforløbene under »Fortryd efter sletning«; afvisning ved polymorf henvisning/mærke.
- Opgraderingstest fra prods commit (`test-steder-navneform-upgrade.sh`): frisk installation + dobbelt migration fra
  prod-grundlaget; den gamle `test-steder-kontekst-upgrade.sh` skærer stadig sin egen blok.
- Anon og medlem via det faktiske REST-kald på viewet: 0 levende, også tomme/skjulte familier, over flere bidder;
  `navneform`-teksten er ikke læsbar.
- Personsletning: purge efter oprettelse, flytning og fortrydelse af en kobling.
- Web/mobil: livsrejsen viser »Kirke (detalje)« pr. begivenhed; to detaljer + én uden ved samme kirke; paritetstesten
  fanger det nye kald i begge apps.

## Rækkefølge og koordinering

**Afstemt med 7b-sessionen 10/12:** L1b binder ingen steder (S7a skriver fakta uden sted; S9 ligger i L2), så ingen
kollision. (1) Begge blokke er rækkefølge-robuste: `test-steder-navneform-upgrade.sh` tester egen blok fra prods commit
og kræver ikke at stå sidst; lander denne før `import-rygrad-l1b` i prod, køres 7b's opgraderingstest fra den nye
prod-commit. (2) `fact_stedform.fact_id` er `ON DELETE CASCADE` (ren afledt binding), så 7b-fortryd af importerede
fakta ikke blokeres af en kobling tilføjet efter aktiveringen; den kaskadeslettede række logges af versionstriggeren.
(3) Ingen afledte kolonner, så `creation_import_projektion()` er uændret.

DDL-blok `steder-navneform` sidst i `db-migrations.sql` → CI grøn → generalprøve på prod-kopi → prod efter ja → merge
(aldrig merge før DDL). 7b-sessionen får tabelformen, når denne spec er godkendt (S9 skal slå op i
`place_navneform`; begge spor tilføjer blokke til `db-migrations.sql`). Mobil: læsningen følger med i samme PR;
redigerings-UI på mobil i #664.

## Åbne punkter

- Skal `place_navneform` også få formerne fra fakta, der *ikke* sammenlægges, ud fra citaterne (rigere S9-opslag)?
  Foreslået: nej i fase 3; S9 tilføjer former, når den binder.
- Navn på operationen i ændringssættet (`steder` foreslået).
