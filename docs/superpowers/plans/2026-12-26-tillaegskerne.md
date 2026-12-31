# Den fælles tillægskerne: byggeplan

> **Til den, der bygger:** brug `superpowers:subagent-driven-development` eller `superpowers:executing-plans`, én opgave ad gangen.
> Trinene har afkrydsningsfelter. Byg i egen worktree. Ingen push til main, ingen prod-DDL og ingen import uden projektejerens særskilte ja.

**Goal:** Et tillæg kan tilføje nye påstande til personer og familier, databasen allerede kender, i ét stykke, uden at ændre en konklusion eller en
eksisterende påstand, og det kan fortrydes igen. Præsenslisterne (#883) og 7b's L2/L3 bruger den samme kerne.

**Architecture:** Kernen er en importart, som en valgfri nøgle i profilen slår til. Alt, et tillæg skriver offentligt, går gennem én ny operation, `tillaeg`,
med navngivne trin (godkendelse, person, accept, faktum, vielse). Udgivelsen er én databasetransaktion: først alle låse, så kontrolsummen af det, databasen
havde, så skrivning, aktivering, optælling og commit. Fælles importfunktioner får kun enkeltlinjede kroge til kernens egne funktioner, så #901's rettelser
stadig passer.

**Tech Stack:** PostgreSQL/PLpgSQL 17 (`schema.sql`, `db-migrations.sql`, `db-rls.sql`, `db-verify.sql`), R (`apply_reimport.R`), Python
(`build_import_manifest.py`, `run_import_chain.py`), tests i `tests/sql/`.

**Spec:** `docs/superpowers/specs/2026-12-24-praesenslister-kendte-personer-design.md` (T1-T8) og
`docs/superpowers/specs/2026-12-26-7b-l2-l3-tillaeg-design.md` (de ni krav). Rammen er Del B i `docs/superpowers/plans/2026-12-25-praesenslister-tillaeg.md`:
B3, B5, B2 og B6. Sletning af bogtekst er B1 (gren `feat/883-bogtekst-database`, PR #943).

**Ordet »tillæg«** betyder her importarten. Tabellen `private.import_godkendelse_tillaeg` og feltet `tillaeg_til` er noget andet: en senere tilføjelse til
godkendelsen af én og samme import. Kernen bruger dem ikke.

## Roadmapkobling

| | |
|---|---|
| Roadmapmål | 7b (L2/L3) er det aktive mål; 7a (#883, præsenslisterne) er det næste. Kernen er fælles forudsætning for begge |
| Værdikædeled | Godkendt afgørelse → publicering → fortrydelse |
| Leverancetype | Generel evne (ikke bundet til en udgave). Ingen ny permanent overflade med udgavens navn |
| Redaktionel værdi | Redaktøren godkender ét ark og får alt eller intet; egne rettelser bliver aldrig overskrevet |
| Læserrettet værdi | Flere oplysninger med kilde på personer, der allerede er på siden. Ses først med 7b's og #883's egne importer |
| Færdigbevis | Opgave 12: opdigtet tillæg gennem hele vejen og tilbage, med to forbindelser, som gæst og som medlem |
| Erstatter | De frosne indlæsere (`load_daa.R`, `post_load_fixup.R`) og håndskrevne prod-ceremonier til nye oplysninger på kendte personer |
| Review-budget | Planen: én runde (Opus), brugt. Pr. PR: én runde (Opus, high). Hele grenen før prod: én Fable og én Codex. Overskridelse noteres i `docs/decisions.md` |
| Modenhed efter planen | »integreret ende-til-ende« lokalt. »Produktionsverificeret« kræver den første rigtige import (7b eller #883) |

## Global Constraints

- Kernen ændrer aldrig en eksisterende konklusion, påstand, relation, familie eller person. Nyt faktum må få sin egen konklusion.
- Vielser og skilsmisser fra et tillæg: kun dato og sted. `assertion.vaerdi_tekst` og `assertion.objekt_id` er altid NULL; en `date_raw`, der ikke er en ren
  dato, afvises. Gælder også i tests, fejltekster og kvitteringer.
- »Ren dato« er ét sted: `private.er_kun_dato(text)` fra grenen `fix/883-vielse-tekst`. Kernen laver ikke sin egen grammatik.
- Nulevende: synligheden ændres ikke, bopæl er aldrig et tilladt prædikat, og væksten for gæster er nul. Fejltekster nævner postnøgle eller id, aldrig navn
  eller værdi.
- Egne hændelser bærer kun id'er, tegnpositioner, regelnavn og kontrolsummer, aldrig bogens ord.
- Repoet er offentligt: kun opdigtede personer, datoer og tekster i prøver og eksempler.
- Hver opgave ændrer `schema.sql`, blokken i `db-migrations.sql` og faste kontrolsummer i `db-verify.sql` i samme commit (»SQL-filerne«, med `db-rls.sql` når
  rettigheder røres). Henvis til kode ved funktions- eller bloknavn, aldrig linjenummer.
- Nye tabeller: triggeren `trg_creation_import` og TRUNCATE-vagten (dog ikke klassen `midlertidig`, som følger `bogtekst_tilladelse`),
  `private.creation_import_tabelklasse()`, `private.person_purge_undtagelser()` og B1's `private.bogtekst_steder()`. Nye tekst- og JSON-kolonner: også
  `bogtekst_steder()` (prøven `register_daekker_katalog`).
- Nye offentlige `red_*`-funktioner: de tre lister (allow-listen i `db-rls.sql`, listerne i `db-verify.sql`, rettighedsblokken i `db-migrations.sql`). En
  offentlig funktion med et andet navn skal på `c1`-listen; kernen laver ingen.
- Databaseblokke: ingen `DROP TRIGGER` (heller ikke `IF EXISTS`) på en eksisterende tabel. Opret triggeren, hvis den mangler i `pg_trigger`, og ret ellers kun
  dens funktion. Sætninger, der låser eksisterende tabeller, står **sidst** i blokken. Set 26/12 ved #943: `DROP TRIGGER IF EXISTS` tog i prod
  `AccessExclusiveLock` på tabellen, men ikke lokalt, og blokken (97 sætninger) tog 23 s mod 0,2-0,6 s lokalt. Låsene holdes til COMMIT, så så længe venter
  læserne.
- Al DDL i prod: frisk sikkerhedskopi (`kraev-frisk`), generalprøve på kopi, navngiven blok, `get_advisors` bagefter, derefter merge.
- Hver ny prøvefil kører i `ci.yml` eller står i `tests/ikke-i-ci.txt` med grund. Hver opgave slutter med ét commit (beskeden står i rækkefølgetabellen), uden
  attribution.

## Review Focus

De fem fejl, prøverne lettest ville overse:

1. **En lås, der tages for sent.** De genbrugte funktioner låser selv rækker og venter. Mangler én række i forlåsningen, er alt grønt med én forbindelse.
   Prøven er opgave 1's to lister og opgave 11b's matrix, ikke enhedsprøverne.
2. **Visningen skifter, uden at en konklusion er ændret.** `person_visnings_fakt` foretrækker en adelstitel, og en ny vielse flytter ægtefællernes
   `visning_floruit`. Kontrolsummen udelader cachen og fanger det ikke; opgave 5b's `red_tillaeg_afslut` skal.
3. **Tomt tæller som grønt.** `import_daekning` ser kun importens egne poster og er tom for et tillæg på grundlagets kilde. Nul forslag, en tom målmængde og
   en optælling, der aldrig skiftede rolle, skal være fejl.
4. **#901 og kernen overskriver hinanden.** Udkastet erstatter CHECK-listen på `creation_import_disposition.art` og tilføjer ord bagest i de samme lister.
   Den, der kommer sidst, kan fjerne den andens ord uden fejl.
5. **Fri tekst, hvor der kun må stå en dato.** Andet end en ren dato i `date_raw`, citatets tekst, hændelsens payload eller en fejltekst.

## Sådan bygges den

### Låseformen (krav 1)

**Valg: alt låses på forhånd i ét kald, før kontrolsummen regnes.** `public.red_tillaeg_laas` er første kald i transaktionen, og den tager **alle** låsene
selv, også dem, programmet i dag tager pr. manifest. Programmet tager ingen. P-numrene er dem i blokken »GLOBAL LÅSEORDEN FOR IMPORTENS WRITERE OG
OVERGANGE« i `schema.sql`; P0 er planens navn for `daa-reimport`. **Udgivelsen venter kun på P0, sin allerførste lås. Alt andet tager den kun, hvis det er
ledigt**; ellers stopper den med `TILLAEG_LAAS_OPTAGET`, før noget er skrevet, og programmet prøver igen:

| Trin | Lås | Ventetid | Hvorfor netop her |
|---|---|---|---|
| P0 | `daa-reimport:<kilde>:<profil>` for alle pakkens **og grundlagets** profiler, sorteret sammen | `lock_timeout` 5 s | alle, der tager den, tager den før alt andet og i samme orden: importprogrammerne og sletningen af en mærket kilde. Den holder importer på samme profil ude, så de ikke spærrer for P1 og P4 |
| P1 | `creation_import`: tillægget `FOR UPDATE`, grundlaget `FOR SHARE`, i id-orden | `NOWAIT` | importens funktioner og sletningen af en mærket kilde låser rækken; de sidste holder også P4 imens |
| P1a | fortryd/slet-låsen `daa-fortryd-slet`, **eksklusiv** fra begyndelsen | forsøg (`try`) | holder `red_fortryd_change_set`, sletningerne og K2 helt ude, før rækkerne tages |
| P1b, P2 | `daa-steder-struktur` (som i `private.steder_struktur_laas()`), `samme_som_mutation` | forsøg | en import på en anden profil holder P2, mens den beder om P7 (ringen nedenfor) |
| P3 | kontrakten `daa-narrative-record-contract`, **delt** | forsøg | alle tager den delt, så den er i praksis altid ledig. Den eneste, der tager den eksklusivt, er den gamle omlægning (`apply_narrative_record_cutover`), som under kontrakt 2 afviser straks efter |
| P4 | skriverlåsen `daa-reimport-writer:<kilde>:<profil>` for alle pakkens profiler, sorteret (samme tekst som i `private.lock_reimport_writer`) | forsøg | importens skriverlås. Uden for importen tager kun sletningerne den |
| P6 | `source_record`: posterne bag pakkens personas og `private.import_narrativer(id,false)` (tom for et tillæg), `FOR UPDATE` i id-orden | `NOWAIT` | biografiens funktioner holder posten og beder så om hele P7 |
| P7 | `LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE` | `NOWAIT` | `red_flyt_barn` og `red_vaelg_foraeldre` holder den og beder så om P1a |
| P8 | `daa-identity-candidates:<kilde>` som forsøg (`try`): **delt ved `udgiv`, eksklusiv ved `fortryd`** | ingen | redaktionens afgørelser holder den, mens de låser personer |
| P9-P13 | personas, identiteter, placeringer, fortolkninger, regellinjer, personer (hele samme person-gruppen), familier, medlemmer, kø | `NOWAIT` | tolv redaktørfunktioner holder en række, før de beder om P7 |
| MAAL (derefter) | målets fakta, påstande, konklusioner, citationer, relationer, godser, organisationer, steder og kilden | `NOWAIT` | samme |

**Grundlagets profiler er med i P0**, fordi udgivelsen også låser grundlagets importrække (P1). Uden dem kunne en skjulning af grundlaget holde P4 og vente på
P1, udgivelsen holde P1 og vente på P1a, og `red_slet_person_helt` holde P1a og vente på P4: 40P01 i 2 af 2 forsøg. Med dem er en import på grundlaget enten
færdig eller slet ikke begyndt. Grundlagets P4 tages ikke; tillægget skriver ingen batch dér.

Profilerne sorteres efter kilde og derefter profilnavn `COLLATE "C"`, som sletningen gør. **Senere kald tager P1-P4 igen** (`red_preflight_reimport_authorization`,
begyndelsen af hver batch og hvert trin gennem `require_reimport_open_batch`); de venter ikke, for transaktionen holder dem allerede. Det gælder også, når
begyndelsen af en batch tager P1a delt oven på den eksklusive, mens en fortrydelse eller sletning står i kø til den (opgave 1, engangsforsøget).

Ved `fortryd` tager `import_overgang_laas` selv P8 eksklusivt. En delt lås først ville derfor blive hævet undervejs, og det kan to transaktioner gensidigt
spærre for. Rækker låses i id-orden pr. tabel, mindst så stærkt som de funktioner, trinene kalder (opgave 1, liste 2). Er noget optaget, eller varer
ventetiden på P0 over 5 s, stopper kaldet med `TILLAEG_LAAS_OPTAGET` (databasens 55P03 oversat, og 40P01 med, selv om
reglen nedenfor siger, at den ikke kan komme; senere i transaktionen oversætter programmet den), og intet
er skrevet. Lige efter P0 sættes `lock_timeout` til 300 ms som værn mod en glemt ventetid. Funktionen må ikke nævne `change_set` før P7: PL/pgSQL henter
tabellens rækketype ved første kald på en forbindelse og venter da på den (målt i opgave 1).

**Hvorfor kun P0 ventes på (besluttet 2026-12-26 efter opgave 1).** Når databasen melder 40P01, venter hver part på noget, en anden holder. Udgivelsen kan
derfor kun være med, hvis en anden venter på noget, den holder, *mens den selv venter*. Den venter kun på P0, og dér holder den højst andre P0-låse. Enhver,
der beder om P0, holder også kun P0-låse (og læselåse på tabeller, som udgivelsen tager uden at vente) og tager dem i samme orden, så ingen ring kan lukkes,
uanset hvor mange der er med. Det gælder, til `red_tillaeg_laas` er færdig; derefter gælder løftet under »Hvad de 300 ms kan og ikke kan«. Påstand (f) i
`laase_inventar` bliver rød, hvis en funktion beder om P0 med en anden lås i hånden, eller tager flere P0 andet end i en løkke med bundet rækkefølge. Den
regel har ingen undtagelser. Rækkefølgen mellem flere kald i samme transaktion ser den ikke. Tre ringe med ventende former er set i forsøg:
- **To parter:** `red_flyt_barn` og `red_vaelg_foraeldre` holder `change_set` og beder så om P1a; biografiens syv funktioner holder deres post (P6) og beder så
  om hele P7. Derfor `NOWAIT` på P6 og P7.
- **To parter:** `red_slet_person_helt` holder P1a og beder så om P4. Planens første udgave tog P4 først og ventede på P1a.
- **Tre parter:** en import på en anden profil holder P2 og beder om hele P7; `red_flyt_barn` holder P7 og beder om P1a; udgivelsen holdt P1a og ventede på P2.
  Uden udgivelsen lykkes begge. Prøven (f) kunne ikke se den, for den ser kun to låse ad gangen, og hvert par for sig er i orden.

Den tredje forsvinder allerede, når P1b-P4 er forsøg. **P1 og P1a er også forsøg**, fordi reglen så er én sætning, der gælder for alle ringe, også med
funktioner, der kommer senere; med ventetid på P1a skal hver ny ring vurderes for sig.

**Prisen:** en sletning, en fortrydelse, en ændring af et gods eller et »samme person«, der er i gang netop da, stopper udgivelsen i stedet for at blive ventet
på. `NOWAIT` på hele `change_set` viger også for den, der bare læser ændringsloggen, og for databasens egen oprydning. Redaktørens kald afbrydes af serveren
efter 8 s, så programmet gør højst tre forsøg i alt med 5 s pause (opgave 11a). Fravalgene står i `docs/decisions.md`.

**Rækkefølgen** er stadig den globale. Den afgør ikke længere, om der kan opstå en ring med udgivelsen, men de senere kald tager låsene igen i den orden, og
`laas_profiler` prøver den.

**Dagens importer er ikke rettet.** De tager stadig P4 før P1b, når de aktiverer, skjuler eller fortryder, og kan give samme fejl mod »Slet helt« (set med en
efterligning af importens låse). Intet skrives halvt. Det er en kendt rest i `schema.sql` og hører til #397 R37B-6; et tillæg er ikke ramt, for det udgives og
fortrydes kun gennem `red_tillaeg_laas`. Det samme gælder sletningerne, som tager P2 og P6-P8 i deres egen orden (låseordenens blok i `schema.sql`).

**Hvad de 300 ms kan og ikke kan.** De får *udgivelsen* til at give op i stedet for at hænge på en glemt lås. De beskytter ikke en
redaktør, der allerede har ventet 0,8 s på P7: hendes eget baglåstjek kører efter 1 s, altså inden de 300 ms er gået, og hun kan få 40P01.
For rækker i målet kan det ikke ske, for `NOWAIT` venter ikke på en optaget række. `FOR UPDATE NOWAIT` venter derimod på en *tabellås* til `lock_timeout`
(målt 301 ms), så låser en anden hele tabellen, kommer `TILLAEG_LAAS_OPTAGET` først efter de 300 ms. Uden for `change_set`, som udgivelsen selv har taget,
er det kun databaseændringer; ingen funktion i `schema.sql` låser en anden tabel så stærkt. Løftet er derfor: **0 × 40P01 for rækker i målet. For en glemt række uden for
målet kan redaktøren få en synlig fejl og må gemme igen, men intet går tabt, og intet udgives halvt.**

**Hvorfor ikke mindre.** P1a delt standser ikke `red_saet_estate`, `red_flyt_estate_relation`, `red_tilfoej_embede`, `red_ret_embede` og
`red_ret_ejerforhold`, som låser en række, før de åbner `change_set` (7b's K12d). P1a eksklusiv standser ikke de tolv funktioner, der gør det samme helt
uden P1a: `red_ret_paastand`, `red_ret_ocr_paastand`, `red_ret_ocr_felt`, `red_reverse_placement_membership`, `red_slet_medierelation_uden_evidens` og
biografiens syv (`red_upsert_`, `red_publicer_`, `red_revider_publiceret_`, `red_revalider_`, `red_kasser_` og `red_tilbagetraek_person_narrative_record` og
`red_fortryd_person_narrative_publication_event`). Dem fanger `NOWAIT`. At give de tolv P1a er rigtigt for #397 R37B-6, men ændrer tolv redaktørfunktioner i
prod og dækker ikke den næste.

### Forløbet

```
Forbered (egne transaktioner, kun private rækker; springes over, når tillægget ikke har ny bogtekst)
Udgiv (én transaktion):
  tidsgrænse og redaktørens id ─► red_tillaeg_laas (alle låse) ─► optælling ─► hver autorisation efterses
                   ─► batch U1: godkendelse, person, accept, faktum, vielse ─► finalize ─► red_import_skrevet
                   ─► batch U2: import_activate ─► finalize ─► optælling (gæst, medlem) ─► red_tillaeg_afslut ─► COMMIT
```

Godkendelsen skrives i samme transaktion som resten. Stopper kontrolsummen, rulles alt tilbage, og et nyt ark er nok; 7b-specens vej (fortryd fra `delvist
skrevet`, genåbn, ny kørsel) er ikke nødvendig.

**Ændringssæt (valg):** hvert trin kræver tom `app.change_set_id` (`TILLAEG_FREMMED_CHANGE_SET`) og åbner intet sæt, ligesom `fact_create` og
`family_marriage`. `log_change` skriver da ingen hændelser; importens skriveliste er journalen. Konsekvens: tillægget står ikke som sæt i ændringsloggen og
kan kun fortrydes samlet. Fortrydelsen får sit eget sæt med overskrift af `import_reverse`, som i dag.

### Hvad en godkendelse bindes til (7b's PR 1b venter på dette)

1. `ark_sha256`: SHA-256 af det godkendte ark, byte for byte.
2. `tilstand_sha256`: `samlet` fra `public.red_tillaeg_status(NULL, p_maal)`, udregnet på den kopi, arket er lavet af. Den dækker kun det offentlige.
   Arket gemmer hele svaret, altså også `dele`, så en stoppet udgivelse kan sige, hvilken del der er ændret.
3. `p_maal`: de personer, familier, godser, organisationer, steder og fortolkninger, arket rører. Hele `p_maal` indgår i `tilstand_sha256`.
4. Hvert forslag for sig: `accept` prøver version og værdiens sum (også når forslaget var accepteret), og hver disposition bærer værdiens sum. En særskilt sum
   af forslagene er derfor ikke med; dækningen fanger et forslag, der er kommet til.

1-3 står i manifestets `tillaeg:godkendelse`-element og i kaldet til `red_tillaeg_laas` (dér som hele tilstanden); er de ikke ens, stopper udgivelsen.

### Skabelon for den nye operation

`samme_som` i `schema.sql` (afsnit D8) er forbilledet; udkastet er flyttet dertil med #965. Registreringen sker én gang,
i opgave 4, for operationen `tillaeg`. Senere trin (også 7b's) registreres kun i `private.tillaeg_trin`.

- [x] `private.ensure_reimport_operations(ARRAY['tillaeg'])`
- [x] `private.validate_reimport_authorization_payload`, `public.red_reimport_batch_result`, `public.red_finalize_reimport`: tælling, navneliste, antal
      nøgler, sum og elementpræfiks. Udkastets ankertekster gælder ikke mere: nye ord står
      sidst, og `synk.py` og `proev_udkast.py --fuld` bruges ikke
- [x] `apply_reimport_helpers.R`: tilladt sæt af tællinger, klassens nøgleform, gren i dispatch og gateway
- [x] `build_import_manifest.py` (bygger, klasse, nøglekontrakt). **Præciseret i bygningen:** klassen står i sin egen `TILLAEG_KLASSER` og ikke i
      `KAEDE_KLASSER` i `run_import_chain.py`, for driveren kræver hver af dem i hver kædefil. Payload-id'et kontrolleres ikke, for payloaden er trinnets
- [x] `db-rls.sql`'s allow-liste, `db-verify.sql`'s lister og en ny kontrolsum pr. ændret funktion, `db-migrations.sql`'s rettighedsblok
- [x] B1's `private.bogtekst_faste_ord()`: operationen `tillaeg`. Regelnavnene kommer med trinnene i opgave 6-9. Id'er, positioner og regelnavn beholder navne fra
      `bogtekst_behold_noegler()`; resten må gerne blive dækket, for fortrydelsen læser skrivelisten

## De ni krav

| Krav (7b-specen, afsnit 10) | Hvor | Prøve |
|---|---|---|
| 1 Alle låse før sammenligningen | Opgave 1, 5b, 11b | `laase_inventar`, `laase_daekket`; `to_forbindelser` (24 celler) |
| 2 Kontrolsum efter låsene, også familier, godser og organisationer | Opgave 5a, 5b | `tilstand_alle_arter`, `tilstand_aendret_stopper` |
| 3 Grundlaget er navngivet, udgivet og dets frist registreret lukket | Opgave 4 | `art_grundlag` |
| 4 Forslag fra grundlaget kan accepteres; accepterede genbruges | Opgave 6 | `accept_grundlag`, `accept_genbrug` |
| 5 Mærket kilde kun ved ny bogtekst | Opgave 4 | `art_bogtekst` |
| 6 Dækning i databasen med egen gren | Opgave 6 | `daekning_glemt_forslag`, `daekning_tomt` |
| 7 Godkendelsen kan pege på grundlagets batches | Opgave 6 | `godkendelse_grundlag` |
| 8 Fristen ser kun tillæggets egne rækker og personer | Opgave 10 | `frist_egne_raekker` |
| 9 Ventegrænse, tidsgrænse og status ved afbrudt forbindelse | Opgave 5b, 11a | `laas_optaget`, `tidsgraense`, `forbindelse_afbrudt` |

- **Krav 1 som skrevet er ikke tilstrækkeligt**: tolv funktioner bruger slet ikke P1a, og to beder om den for sent (ovenfor).
- **Krav 7:** ingen gren i `red_apply_reimport_import_godkendelse`, som #901 ændrer syv steder, og hvis payload bærer hele manifester (bogtekst). Kernen har
  sit eget trin, der skriver den samme tabel. CHECK om mindst én batch er uændret, som krævet.
- **Krav 8 er allerede opfyldt** uden nye personer (`import_vindue_vurder` ser kun egne rækker). Kun en prøve; B9 tager det op igen.
- **Krav 3 har en rest i prod:** 7b skal registrere grundlagets frist lukket med `red_luk_import_vindue`: eget ja, og det kan ikke gøres om.

## Rækkefølge

| Opgave | Indhold | Afhænger af | Prod-blok | Commit |
|---|---|---|---|---|
| 1 | Låselister og forprøve af fortrydelsen | intet | ingen | `test(import): låselister og forprøve af fortrydelsens forventning` |
| 5a | Kontrolsum og status, læsende (B2) | intet | `tillaeg-status` | `feat(import): kontrolsum over det, et tillæg bygger på` |
| 2 | Udsnit og ren dato i Python | `fix/883-vielse-tekst` | `tillaeg-binding` | `feat(import): udsnit af bogens tekst til tillæg` |
| 3 | Bindinger, der kan blive gældende | 2, Bardenfleths DDL-PR | `tillaeg-binding` | `feat(import): bindinger for erhverv, vielse og skilsmisse` |
| 4 | Importarten og operationen `tillaeg` (B3) | B1, Bardenfleths DDL-PR | `tillaeg-kerne` | `feat(import): importarten tillæg` |
| 5b | Lås, bevis og afslutning af udgivelsen (B2) | 1, 2, 4, 5a | `tillaeg-kerne` | `feat(import): lås, bevis og afslutning for udgivelse i ét stykke` |
| 6 | Trinnene `godkendelse` og `accept`, og dækning | 5b | `tillaeg-kerne` | `feat(import): godkendelse, accept og dækning for tillæg` |
| 7 | Trinnet `person`: bindingen `kendt_person` (B3) | 6 | `tillaeg-kerne` | `feat(import): binding til kendt person` |
| 8 | Trinnet `faktum` (B5) | 3, 7 | `tillaeg-kerne` | `feat(import): tillæg skriver fakta på kendte personer` |
| 9 | Trinnet `vielse` (B5) | 3, 7 | `tillaeg-kerne` | `feat(import): tillæg skriver dato og sted for vielser` |
| 10 | Fortrydelse (B6) | 8, 9 | ingen ny | `test(import): tillæg kan fortrydes som ét stykke` |
| 11a | Programmet (B2) | 8, 9, 10 | ingen | `feat(import): programmet udgiver og fortryder et tillæg i én transaktion` |
| 11b | Prøven med to forbindelser (B2) | 11a | ingen | `test(import): tillæg og redaktør på samme tid` |
| 12 | Hele vejen, opgradering og prod-værktøj | alle | alle tre | to, se opgaven |

**Før #901 er i main:** opgave 1 og 5a helt og opgave 2, så snart `fix/883-vielse-tekst` er i main. De rører hverken #901's 21 funktioner eller dens Python-
og R-filer. 7b's PR 1b venter kun på 5a. Opgave 3 kan skrives, men `validate_interpretation_promotion_items` er blandt de 21.

**Opfyldt 27/12:** Bardenfleths DDL er i main (#965) og i prod (§128). Indtil da gjaldt: de 21 rettelser lå i `udkast-klassisk.sql`, ikke i `schema.sql`. Opgave 3, 4 og 5b-12 venter på Bardenfleths egen
DDL-PR, som flytter dem ind i `schema.sql`; en merge af #901 alene er ikke nok. Bardenfleth går først i prod (besluttet 25/12), så rækkefølgen dér er: B1 (§124),
`er_kun_dato` (blokken `vielse-tekst`), `tillaeg-status`, Bardenfleths DDL, `tillaeg-binding`, `tillaeg-kerne`. (Databasedelen af B2 kommer før B5, fordi skriverne kun må køre med dens bevis.)

**7b leverer selv:** forundersøgelse, forslag og ark; regler for floruit, dåb, begravelse, tilnavn og dekoration; delte værdier og dato med sted for
personfakta (`vaerdi_tekst`-siden), som dens allerede gemte forslag kræver; godser og embeder som et nyt trin (`relation`); opslag af steder; egne prøver
efter spec 11.3. Reglerne og skriveren for `event.marriage` og `event.divorce` er kernens. **#883 leverer selv** B4, se sidst i planen.

### Opgave 1: Låselister og forprøve af fortrydelsen

**Rammer i prod:** intet (kun test). **Tilbage:** fjern filerne. **Filer:** opret `tests/sql/tillaeg-laase-inventar.py`,
`tests/sql/tillaeg-laase-inventar.tsv`, `tests/sql/test-fortryd-forventning.sql`; ret `.github/workflows/ci.yml` (jobbet python og et PostgreSQL-job).

**Interfaces:** `python3 tests/sql/tillaeg-laase-inventar.py [--skriv]`, exit 0/1. Læser `schema.sql` efter samme metode som
`tests/sql/person-purge-lock-inventory.py`. To lister i samme fil:

- **Liste 1, redaktørens funktioner:** funktion, P1a (ingen/delt/eksklusiv), rækkelåse før og efter `begin_change_set`, låse via triggere, klasse. `K1` kun
  `change_set`; `K2` række først, med P1a; `K3` række først, uden P1a; `K4` P1a eksklusiv; `K5` P2 først.
- **Liste 2, det trinene selv låser:** kalder, tabel, styrke, hvilke rækker. Læst i koden skal den mindst vise:
  - `decide_interpretation_core`: den gældende fortolkning `FOR UPDATE`. `require_reimport_open_batch`: P4 og batchrækken.
  - `decide_source_persona_identity`: persona og identitet `FOR UPDATE`; derefter `lock_family_rows`, som tager personen, **alle** dens familier og **alle**
    medlemsrækker i dem `FOR UPDATE`. `lock_identity_people`: personer `FOR UPDATE`.
  - `validate_interpretation_promotion_items`: fortolkning, **`interpretation_promotion_rule_line`**, persona og identitet `FOR UPDATE`;
    **`source_persona_placement`** og faktum `FOR SHARE`; påstand `FOR NO KEY UPDATE`.
  - `import_overgang_laas`: P2, narrativernes `source_record`, P7; ved fortryd P8 eksklusiv og personas; personer, familier, medlemmer, kø.
  - Fremmednøgler ved INSERT: kilde, sted, person og familie (`FOR KEY SHARE`, taget af databasen selv). En påstands og en konklusions faktum har ingen
    fremmednøgle; det låses `FOR KEY SHARE` af triggere.
- **Nye godser og organisationer** har intet id i arket og kan ikke stå i `p_maal`. De er dækket af P7: `red_opret_estate` og `red_opret_organisation` kalder
  `begin_change_set` før INSERT og står på liste 1 som `K1`. Et trin, der opretter dem (7b's `relation`), slår navnet op igen efter låsene og stopper, hvis
  det findes.

- [x] Skriv prøven `laase_inventar` med påstandene: (a) enhver offentlig funktion, der når `begin_change_set`, står på liste 1; (b) kun navngivne funktioner tager
      P0-P2 eller P4 **efter** `change_set`, også gennem triggere og kaldte funktioner: `red_flyt_barn` og `red_vaelg_foraeldre` (P1a),
      `red_slet_person_helt` (P1, P2) og `red_slet_kildetekst` (P1); (c) redaktørens K3 er præcis de tolv navngivne funktioner; (d) liste 2 følger kald til
      bunds og indeholder linjerne ovenfor; (e) begge er lig den gemte fil; (f) enhver offentlig funktion, også importens, tager P0, P1, P1a, P1b, P2, P3, P4,
      P6, P7 og P8 i den orden. **P0 med en anden lås i hånden, eller flere P0 i en rækkefølge, der ikke er bundet, kan ikke
      undtages**; det er den regel, udgivelsen hviler på. De 87 andre omvendte par står ved
      navn under ni grunde. (f) ser kun ringe med to parter. Et nyt navn, og et kendt, der ikke længere passer, giver exit 1.
- [x] Prøven kan ikke læse dynamisk SQL. De funktioner, der bruger det, står ved navn med det, de gør, bundet til en kontrolsum af sætningerne. Et
      låsenavn, der ikke står helt og på den lukkede liste, en trigger i en tekststreng uden for de kendte løkker, `CREATE PROCEDURE` og en fjernet kontrakt 2-afvisning giver exit 1.
- [x] Skriv den negative prøve `laase_inventar_fanger`: 26 opdigtede brud giver hver exit 1, bl.a. P0 efter P1a og efter en personrække, P0 for kilde 2
      før kilde 1, `ORDER BY … DESC` i sletningens løkke, et låsenavn sat sammen af stykker, P1a efter
      `begin_change_set`, P4 før P1a, en låsenøgle som parameter eller variabel, `EXECUTE … FOR UPDATE` i en kendt funktion og en post på hver navneliste, der
      ikke længere passer.
- [x] Kør. Før: `FEJL laase_inventar: 0 linjer i facit`. Efter: `OK laase_inventar: 113 + 573 linjer, K3=12, 5 kendte sene advisory-låse,
      87 kendte omvendte par` og `OK laase_inventar_fanger: 26 af 26 opdigtede brud fanget`.
      (Første udgave af (b) og (c) ventede 0 og 5 og slog fejl; det gav den nye låseform.)
- [x] Skriv forprøven `fortryd_forventning_stabil` på 7b's eksisterende importfixtur: skjul, `import_fortryd_beregn`, rul tilbage; skjul igen og regn igen i
      en ny transaktion et sekund senere. **Uden publicerede biografier skal `preview_sha256` og `saet_sha256` være ens; med skal de være forskellige, og kun i
      `private.narrative_publication_event`.** Der skriver skjulningen selv tilbagetrækninger med nyt id, tidspunkt og nummer på ændringssættet. Opgave 10 og
      11a hviler på det første, og `TILLAEG_BIOGRAFI` (opgave 5b) på det andet. Ændrer et af svarene sig: **stop før opgave 5b.**
- [x] Engangsforsøg med to og tre forbindelser (ikke i CI), på 7b's importfixtur med rigtige redaktørkald og en efterligning af `red_tillaeg_laas` til og med
      P7, så P1-P4 og P7 igen med 1 ms ventetid, og højst tre forsøg med 5 s pause. Redaktøren var først og stod i sit vindue, kom mens udgivelsen stod efter
      P1a, eller kom efter alle låse. **0 × 40P01 i 54 kørsler, og alle parter lykkedes hver gang, udgivelsen senest i 2. forsøg:**

| Den anden | Først, standset i sit vindue | Kørsler |
|---|---|---|
| `red_slet_person_helt`, `red_fortryd_change_set` (stop efter P1a) | optaget (P1a) | 2 × 3 hver |
| `red_flyt_barn`, `red_vaelg_foraeldre` (stop efter `begin_change_set`) | optaget (P7) | 2 × 3 hver |
| `red_revider_publiceret_person_narrative_record` (stop mellem P6 og P7) | optaget (P6) | 2 × 3 |
| mærket kilde: `red_slet_person_helt`, `red_slet_kildetekst` (stop efter P1a) | udgivelsen venter på P0 og lykkes i 1. forsøg | 3 × 3 hver |
| tre parter: import på en anden profil (efterligning) og `red_flyt_barn` | optaget (P2) | 3 |
| tre parter: skjulning af grundlaget (efterligning, stop efter P4) og `red_slet_person_helt` | udgivelsen venter på P0, derefter optaget (P1a) | 3 |

      Kontroller med ventetid gav 40P01: P7 mod `red_flyt_barn` og `red_vaelg_foraeldre`, P6 efter P7 mod biografien, P4 før P1a mod `red_slet_person_helt`, og
      de tre parter i 2 af 2, når udgivelsen ventede på P1a og P2 (importen fik fejlen). Ringen gennem
      grundlaget gav 40P01 i 2 af 2, når udgivelsen kun tog P0 for sin egen profil. Uden udgivelsen lykkedes de to andre i begge ringe.

### Opgave 2: Udsnit og ren dato i Python

7b's gemte vielser har dato, sted og ægtefælle i ét stykke, så datoen skal klippes ud. Personfakta klippes ikke. **Forudsætning:** `private.er_kun_dato(text)
RETURNS boolean` og dens fixtur er i main. Den tager kun datoordene fra `fact_create_har_sted` og afviser NULL og mærker som »født« og »falden«. Kernen ændrer
den ikke.

**Rammer i prod:** tre nye, private funktioner; ingen klient kan kalde dem. **Tilbage:** `DROP FUNCTION` i fortryd-filen. **Filer:** ret `schema.sql`, `db-migrations.sql` (ny
blok `tillaeg-binding`), `tests/sql/test-tillaeg-kerne.sql` (opret, hvis 5a ikke har gjort det); opret `.claude/skills/daa-extract/scripts/tillaeg_dato.py`,
`test_tillaeg_dato.py`.

**Interfaces:**
- `private.tillaeg_udsnit(p_raw text, p_fra integer, p_til integer) RETURNS text IMMUTABLE`: nulbaseret, `p_til` ikke med, som `char_from`/`char_to` ellers i
  importen; `TILLAEG_UDSNIT_UGYLDIG` uden for teksten, når udsnittet ikke har et eneste ordtegn, og når det deler et ord eller tal. Et »ca.« foran datoen kan
  udelades, uden at udsnittet fejler; det skal arket vise.
- `private.tillaeg_har_ordtegn(p_tekst text) RETURNS boolean IMMUTABLE`: det eneste sted, et ordtegn er defineret (på tegnenes numre, så svaret er det samme
  i alle sorteringer). Tal og bogstaver er ordtegn; blanktegn, tegnsætning, symboler, usynlige tegn og løse accenter er ikke.
- `private.tillaeg_deler_ord(p_tekst text, p_sted integer) RETURNS boolean IMMUTABLE`: grænsen. Cifre med streg eller skråstreg imellem (`-`, `/`, U+2010-U+2015,
  U+2212, U+2044) er ét tal, også med mellemrum eller linjeskift om stregen: »1670« kan ikke klippes ud af »1670 - 71«. En dagsperiode som »4.-5. maj« er ét
  stykke. Nulbredde-mellemrum og retningsmærker tænkes væk; blød bindestreg og sammenbindere binder ved selve snittet og tænkes væk, når der ledes efter en
  periode, og der ses højst 40 tegn til hver side. Følger: »1712« kan heller ikke klippes ud af »1712 - 1780«, og en dato umiddelbart før » - 5 børn«
  afvises; hellere et nej for meget end et halvt årstal. Kendte rester: står der et bogstav før stregen (»28. april-3. maj 1712«), kan slutdatoen klippes ud,
  og »1670« kan klippes ud ved dobbelt eller bred streg, »~«, »…«, parentes eller »c.« efter stregen (»1670 --71«, »1670-(71)«). Arket viser bogens ord.
  To nummererede vielser med en streg imellem (»g. 1° 1712 – 2° 1715«) giver nej for den første dato; med komma eller semikolon går det. **Før skriveren af
  vielser bygges (opgave 9): tæl, hvor tit den form står i listerne og i 7b's poster.** Er den hyppig, undtages en streg fulgt af et ordenstal.
- `tillaeg_dato.er_kun_dato(tekst: str | None) -> bool`, samme svar som SQL, så arket og databasen aldrig er uenige.

- [x] Skriv `udsnit`: »g. 4. maj 1712 i Lilleby« med datoens positioner giver »4. maj 1712«; et udsnit, der stopper midt i »1712«, afvises.
- [x] Skriv `test_samme_svar_som_sql_fixturet` (Python mod den fixtur, SQL-prøven bruger) og føj disse til fixturen, hvis de mangler: NULL, tom, »f. 4. maj
      1712«, »4. maj 1712 Lilleby«, »4. maj 1712, se note«, linjeskift, hårdt mellemrum. Alle afvises.
- [x] Kør `psql -d <lokal> -v ON_ERROR_STOP=1 -v gruppe=udsnit -f tests/sql/test-tillaeg-kerne.sql`. Før koden: `function private.tillaeg_udsnit(text,
      integer, integer) does not exist`. Efter: `OK tillaeg-kerne: udsnit`.

### Opgave 3: Bindinger, der kan blive gældende

En binding er forbindelsen fra bogens ord til påstanden. I dag kan kun navn, tilnavn, titel, fødsel og død bindes.

**Rammer i prod:** blokken `tillaeg-binding`. Rører læsernes `public_person_facts` gennem `binding_value_matches`, derfor egen blok og måling. **Tilbage:**
`docs/runbooks/2026-12-27-tillaeg-binding-ddl-fortryd.sql`: de gamle funktionskroppe og den gamle CHECK, så længe ingen binding bruger de nye former. **Filer:** ret `schema.sql`, `db-migrations.sql`, `db-verify.sql`; opret
`tests/sql/test-tillaeg-binding.sql`.

**Interfaces:**
- `interpretation_promotion_rule_mode_check`: faktatypen `erhverv` tilføjes `text_assertion`; ny `rule_mode='family_event'` (`interpretation_kind='event'`,
  `target_type='assertion'`, faktatype `vielse` eller `skilsmisse`, `value_kind='date_span'`).
- Kontrollen af, at reglens `value_kind` er prædikatets (`validate_interpretation_promotion_rule_predicate` og `add_interpretation_promotion_rule_version`),
  får præcis én undtagelse: prædikat `event` med regel `date_span` i `family_event`.
- `private.binding_value_matches(...)`: ny gren `date_span`: `vaerdi_tekst` er NULL, og `date_raw` er enten NULL eller både en ren dato (`er_kun_dato`) og
  står som hele ord i værdiens `raw`, og `raw` har mindst ét ordtegn, også uden dato. Samme signatur. Reglen står i `private.date_span_matches(p_interpretation_value jsonb, p_vaerdi_tekst text,
  p_date_raw text) RETURNS boolean IMMUTABLE`, så tekst og dato ikke bliver langsommere. Datoen må være et kortere, helt stykke (»1712« af »4. maj 1712«).
- `private.family_event_binding_ok(p_promotion_id uuid) RETURNS boolean STABLE`: accepteret, gældende version; faktum på en familie; rigtig faktatype;
  bogpostens person (gruppen) er partner i familien; `vaerdi_tekst`, `objekt_type` og `objekt_id` er NULL; `date_raw` er NULL eller en ren dato.
- `private.assertion_binding_current(uuid)`: én krog, `OR private.family_event_binding_ok(p_promotion_id)`. Hovedgrenen gælder kun `text_assertion`; ellers
  kunne en vielse skrevet på en person blive gældende uden partnertjekket. **En krog skal være plpgsql og begynde med et billigt opslag af reglen:** som
  SQL-funktion blev den planlagt ved hvert kald, og et bindingstjek tog 2 ms i stedet for 0,06 ms. Prøven `binding_uaendret` holder øje med det.
- `private.validate_interpretation_promotion_items(jsonb,boolean)`: `date_span` afvises med `EVIDENCE_PROMOTION_FAMILY_EVENT_WRITER`, før personen, faktaet
  og værdien ses på, uanset om målet er en familie eller en person, så kun kernens skriver laver den.
- Regelrækker: `person.occupation` → `erhverv` (tekst), `event.marriage` → `vielse`, `event.divorce` → `skilsmisse`.
- **Følger af den første række:** `person.occupation` står nu i `private.interpretation_predicate_promotable`, så redaktionens »ret påstand« og »ret
  OCR« tager et erhverv. »Ret OCR« gjorde det allerede før blokken; kun »ret påstand« er ny. »Ret påstand« kan erstatte ét erhverv med et andet erhverv på
  samme person, præcis som for titler i dag, og et bundet erhverv afvises (`PAASTAND_BINDING_BRYDES`). Et bundet erhverv får link til bogposten hos læseren,
  som en titel.
- Blokken »Trin 5b del 2a« i `db-migrations.sql` genskaber ikke længere den gamle CHECK, når den udvidede findes; ellers kunne filen ikke køres to gange.

`public_person_facts` har sin egen kopi af bindingstjekket og får samme betingelse, `rule_mode='text_assertion'`; ellers gav en familieregel på en persons
eget faktum gæsten en henvisning, som enkeltopslaget afviser. Den læser kun fakta på personer; vielser vises derfor med kildens udgave og side, uden link til
bogposten. 7b føjer regelrækker til og bygger grenen for en dato med sted (PR 2), men ændrer ikke `date_span` og `family_event_binding_ok`.

**Til den, der bygger skriveren af vielser** (fundet ved afprøvning, ikke løst her):
- Fuld sletning af ægtefællen, når bindingen er lavet på den andens bogpost, stopper med `PURGE_BLOKERET: anden_promotion`. En binding, en import selv har
  oprettet, går en anden vej i sletningen. Skriveren skal have en prøve af begge ægtefæller, så ingen ender med ikke at kunne slettes.
- `date_span_matches` bliver hurtigt langsommere med længden: 6.000 tegn tog 0,13-0,34 s, og 60.000 tegn 12 s. Intet i databasen begrænser fortolkningens
  `raw`. Skriveren skal derfor have et loft over længden af `raw` og gemme vielsens egne ord, ikke hele posten.
- Dækkes bogens tekst efter en sletning, er datoen ikke længere en dato, og bindingen holder op med at gælde.

**Plads til 7b's læste værdier** (fx året bag »s.å.«): 7b bygger selv en regeltype, hvor værdien er læst i sammenhængen. `binding_value_matches` skrives
derfor som én gren pr. `value_kind`, og `assertion_binding_current` som en liste af kroge, så en gren og en krog kan føjes til uden at røre de andre.

- [x] Skriv `binding_familie`: ny vielse er gældende; den ophører, når fortolkningen får en ny version, `date_raw` ændres eller ikke er en ren dato,
      `vaerdi_tekst` sættes, faktaets type skifter, eller partneren fjernes. Ét tilfælde ad gangen.
- [x] Skriv `binding_erhverv` og `binding_uaendret`: alle bindinger i fixturen fra `tests/sql/test-binding-gaeldende.sql` har samme svar som før.
- [x] Skriv `laesere_uaendret`: `public_person_facts` mod `tests/sql/fixtures/public_person_facts_reference.sql`, som gæst og medlem;
      `text_revision_binding_set` og B1's `bogtekst_gyldige_udgivelser` giver samme svar og afviser ikke de nye former.
- [x] Skriv `vaerktoejer_uaendret`: `interpretation_control_classification.sql` og `interpretation_promotion_targets.sql` tager **alle** aktive regler med mål
      i påstande. De tre nye må ikke give nye kort i gamle kilder; udelad dem dér, eller vis, at udskriften er ens. (De er udeladt dér og i
      `interpretation_control_rows.sql`, `tekstrevision_afstemning.sql` og `maal_trin6c2.sql`. Et værktøj, der skal vise dem, skal selv tage dem med.)
- [x] Skriv `binding_kun_skriver`: `red_promote_interpretations_batch` med en vielse giver `EVIDENCE_PROMOTION_FAMILY_EVENT_WRITER`.
- [x] Kør `psql … -f tests/sql/test-tillaeg-binding.sql`. Før: brud på `interpretation_promotion_rule_mode_check`. Efter: `OK tillaeg-binding (6)`.
- [x] Mål `public_person_facts` for 200 personer på kopien før og efter. Mere end 10 % langsommere: stop.

### Opgave 4: Importarten og operationen `tillaeg`

**Rammer i prod:** nye private funktioner, én offentlig, og små indskud i elleve fælles funktioner (se »Præciseret i bygningen«). En import uden nøglen er uændret. **Tilbage:** de gamle
kroppe fra fortryd-filen, så længe ingen profil har nøglen. **Filer (4-10):** ret SQL-filerne, `tests/sql/test-tillaeg-kerne.sql` og fixturen fra 5a (her en
mærket kilde). Kun afvigelser nævnes herefter.

**Interfaces:**
- Profilnøgle `tillaeg` i `writer_config`: `{"grundlag": <import_key>|null, "bogtekst": "ny"|"ingen", "praedikater": [..]}`. Mangler nøglen, gælder dagens
  regler. `private.tillaeg_config_ok(p_config jsonb) RETURNS boolean`; prædikaterne skal stå på en lukket liste (`private.tillaeg_praedikater()`), hvor bopæl
  og `relation.parent` ikke findes. `validate_reimport_writer_config` får én krog.
- `private.import_tillaeg_config(p_import_id uuid) RETURNS jsonb STABLE`: NULL for andre importer. Alle importens profiler skal have samme nøgle, ellers
  `TILLAEG_PROFIL_BLANDET`.
- `private.tillaeg_forudsaetning(p_import_id uuid) RETURNS void`: `TILLAEG_GRUNDLAG_UKENDT` og med samme forstavelse `…_KILDE` (anden kilde),
  `…_IKKE_UDGIVET`, `…_FRIST_AABEN` (`vindue_lukket_at IS NULL`); `TILLAEG_KILDE_IKKE_MAERKET` (`bogtekst='ny'` uden række i `private.bogtekst_sletbar`);
  `TILLAEG_BOGTEKST_GRUNDLAG` (`ingen` uden grundlag).
- `public.red_apply_reimport_tillaeg(p_batch_id uuid, p_element_id text, p_payload jsonb) RETURNS jsonb`; element `tillaeg:<trin>:<nøgle>`. Kun til
  redaktørrollen. Fælles kontrol: åben batch, elementets payload er den autoriserede, importen er et tillæg, tom `app.change_set_id`
  (`TILLAEG_FREMMED_CHANGE_SET`), genafspilning giver den gemte kvittering. Hændelsen bærer `{trin, authorized_payload_sha256, result_receipt}` og aldrig
  payloaden.
- `private.tillaeg_trin() RETURNS TABLE(trin text, nr integer, funktion regprocedure, tabeller text[])`: dispatchtabellen. `tabeller` er de tabeller af
  klassen `slettes`, trinet må indsætte i (bruges i 5b). Hver trinfunktion er `(p_import private.creation_import, p_batch private.reimport_batch, p_noegle
  text, p_payload jsonb) RETURNS jsonb`. 7b tilføjer `relation` her. Ukendt trin: `TILLAEG_TRIN_UKENDT`.
- Begge veje er lukket: i et tillæg er kun `tillaeg`, `import_activate`, `import_hide`, `import_reverse` og, ved `bogtekst='ny'`, de private forberedende
  operationer tilladt (`TILLAEG_OPERATION_FORBUDT`); i alle andre importer afvises `tillaeg` (`TILLAEG_IKKE_TILLAEG`). Kontrollen ligger i
  `validate_reimport_authorization_payload`'s kalder for importer (`red_authorize_import_reimport`), som ikke er blandt de 21, og igen i
  `red_apply_reimport_tillaeg`.

**Præciseret i bygningen:**
- **De fælles funktioner er elleve:** `validate_reimport_writer_config`, `validate_reimport_authorization_payload`, `red_authorize_import_reimport`, `red_authorize_reimport`,
  `red_begin_reimport`, `begin_import_kerne`, `red_finalize_reimport`, `red_reimport_batch_result`, `red_finalize_import_batch`, `bogtekst_faste_ord` og
  `bogtekst_element_noegler`. De ti første har kun fået linjer. I `bogtekst_element_noegler` er et udtryk pakket ind: `substr(…)` er blevet
  `coalesce((private.tillaeg_element_led(…))[2],substr(…))`, som giver det samme for alle andre elementer end tillæggets.
  Siden er den også begyndt at læse `bevis.persona_id`, som kun vielsens pakke har (opgave 9). Blokkens udgangspunkt er
  `bdf2e260a` (bindingerne er i prod, §129).
- **Spærringen ligger også i `begin_import_kerne`.** En autorisation fra `red_authorize_reimport` kender ingen import, men kan åbne en batch i en. Kontrollen i
  `red_authorize_import_reimport` alene kunne altså gås uden om. Begge kalder `private.tillaeg_kraev_operationer(import, antal)`, som også kalder
  `tillaeg_forudsaetning`, undtagen for skjul og fortryd: de må aldrig afhænge af grundlagets tilstand.
- **`private.tillaeg_operationer()`** har en linje pr. operation: `altid`, `ny_bogtekst` eller `aldrig`. db-verify sammenholder den med tabellens CHECK. De private
  forberedende er `source_evidence`, `clause_evidence`, `header_evidence`, `record_placement`, `record_persona_create`, `relation_persona` og
  `interpretation_proposal`. `import_godkendelse`, `interpretation_accept` og `identity_rule` er forbudt: tillæggets egne trin afløser dem.
- **Kontrollen, når batchen afsluttes,** er `private.tillaeg_kontroller(import, batch)`, kaldt i `red_finalize_import_batch`, én gang pr. batch. En batch, der ikke
  afsluttes der, kan ikke gemmes. Den læser skrivelisten og ser derfor ikke en skrivning, som fangsten var slået fra under.
  - **`TILLAEG_FREMMED_SKRIVNING`:** hver række i klassen `slettes`, og i skelettets tabeller i `public` (fx en linje), skal bære et af autorisationens
    elementer. Ellers har en anden funktion (redaktionens, eller en almindelig genimport i samme transaktion) skrevet under batchen, og rækken ville blive
    tillæggets. De syv forberedende operationer mærker ikke altid deres rækker, men skriver kun `skelet` i `private` (målt på alle importprøverne), så de er
    fri. Det gælder også de to tabeller `…_placement_decision`, selv om de kan ændre, hvor en post står i slægten: `record_placement` mærker ikke sine egne.
  - **Skjul og fortryd** sletter og retter, og de eneste nye rækker, de laver i de samme tabeller, er `private.narrative_publication_event` (målt) og de
    afledte. Enhver anden ny række giver samme kode; ellers ville en fremmed persons række blive tillæggets og slettes ved fortrydelsen. Tilladt uden at være
    målt, så en fortrydelse aldrig spærres: `private.narrative_record_publication` og `text_mention`. En fremmed række, skrevet *før* fortrydelsens eget kald,
    stopper allerede på forhåndsvisningen (`IMPORT_FORTRYD_PREVIEW_AENDRET`).
  - **`TILLAEG_NY_BOGTEKST`:** ved `ingen` ingen skrivning i bogens fem tabeller, `narrative`, `private.source_rendition` eller `private.extraction_run`. Hverken
    `interpretation` eller `citation` er på listen; se opgave 5b og 6.
- **`TILLAEG_NOEGLE_UKENDT`:** `red_authorize_reimport` kalder `private.tillaeg_kraev_noegler(kilde, elementer)` lige før autorisationen gemmes, og
  `red_authorize_import_reimport` går gennem den. Nøglen skal være et uuid eller en SHA-256 (evt. med `#n`), `import_key` på en import af samme kilde eller nøglen
  på en post eller en persona, der findes; en fortolknings nøgle er altid et uuid. Et navn eller en dato kan have formen (»kvastebro«, »1712-05-04«) og ville ellers stå i
  autorisationen for altid. Fejlen nævner ikke nøglen, og andre elementer prøves ikke. **Følge:** et manifest med trin autoriseres først, når Forbered er gemt; personaen
  kan ikke skrives i samme manifest som trinnet (Python tager kun `tillaeg` alene, og programmet autoriserer ét manifest ad gangen).
  - **De andre veje til en autorisation kan ikke bære et tillægselement:** `…_reversal` og `…_cutover` gemmer altid tomme elementer. `…_name_completion` gemmer
    fire faste nøgler, og de indlejrede elementer skal hedde `name-completion:<en post, der findes>`. `…_cases` og `…_case_reversal` skriver i en anden tabel
    (`reimport_case_authorization`), har egne elementer og er lukket, siden kontrakten blev version 2. Ingen rolle kan skrive direkte i tabellen.
- **`TILLAEG_IMPORTNOEGLE_UGYLDIG`:** `tillaeg_forudsaetning` prøver først, at importens `import_key` har nøglens form, så det opdages ved den første autorisation.
- **`TILLAEG_UDEN_IMPORT`:** `red_begin_reimport` afviser en profil med nøglen. Importens egen vej kalder `begin_reimport_kerne` direkte og rammes ikke.
- **`TILLAEG_PROFIL_MANGLER`:** findes en af importens profiler ikke, stopper `import_tillaeg_config`. Profiler kan ikke slettes, så en almindelig import mærker det aldrig.
- **Et tillæg må have et andet, udgivet tillæg som grundlag:** en senere rettelse til samme liste. Reglerne er de samme som for enhver import.
- **`private.tillaeg_praedikater()`** er de tyve prædikater, kernen og 7b's sortering skriver. Børn og andre familieled er heller ikke med. Flere tilføjes her.
- **Formen på nøglen** tager også `ingen` uden grundlag; det afvises af `tillaeg_forudsaetning` med sin egen kode.
- **`red_apply_reimport_tillaeg`** mærker elementet (`app.creation_import_element`), så skrivelisten bærer det. Trinnet må ikke efterlade et åbent ændringssæt eller
  ændre importens to indstillinger (`TILLAEG_TRIN_INDSTILLING`; slår et trin dem fra og til igen, ses det ikke).
- **Fejl fra et trin** kan bære bogens ord, så skriveren fanger dem. Begynder beskeden med en kode (`STORE_BOGSTAVER_MED_STREG`, alene eller fulgt af kolon
  eller mellemrum), rejses koden, og resten falder væk; ellers `TILLAEG_TRIN_FEJL`.
  DETAIL er kun elementet, SQLSTATE og reglens navn; et trins egen DETAIL følger ikke med. For 55P03, 40P01, 40001 og 57014 beholdes SQLSTATE (uden egen kode
  hedder den `TILLAEG_TRIN_AFBRUDT`), så programmet kan sige hvorfor. **Kun `red_tillaeg_laas` giver et nyt forsøg** (opgave 11a); en optaget lås i et trin
  stopper straks. Hvert trin er derfor en delransaktion: mål det i `faktum_varighed`, og sammenlign aldrig
  en rækkes `xmin` med transaktionens id i opgave 5b-10.
- **Kvitteringen** prøves af `private.tillaeg_kvittering_ok` (`TILLAEG_KVITTERING_UGYLDIG`): teksten `status` skal være der; hvert feltnavn står på listen
  `private.tillaeg_kvittering_ord()`; værdierne er tal, sandt/falsk, null, uuid, SHA-256, et ord fra listen eller en nøgle, der findes (elementets, importens,
  en posts eller en personas). Nøgleform alene er ikke nok: »kvastebro« har den også. Et nyt trin føjer sine ord til listen i sin egen opgave.
- **Dispatchtabellen er tom.** db-verify prøver formen på hver linje. `tillaeg-laase-inventar.py` kan ikke følge kaldet: når et trin kommer til, skal dets
  låse stå i `DYNAMISK` for `red_apply_reimport_tillaeg`.
- **Manifestet** har elementet `{trin, noegle}`; nøglen må aldrig bære navne eller tekst, for den gemmes i autorisationen og hændelsen og kan ikke dækkes.
  Formen er den samme i SQL (`private.tillaeg_element_led`, også i autorisationen), Python og R: 1-200 tegn af `a-z A-Z 0-9 . _ : # -`, først et bogstav eller tal,
  skråstreg kun i præsenslisternes nøgler for ægtefælle og forælder (`liste#012/v1`, `/f1`),
  og aldrig et stort bogstav fulgt af to små. De tre læser de samme eksempler (`tests/sql/import-kontrol/tillaeg-noegler.json`). Formen kan ikke afvise alle
  navne og datoer; det gør `TILLAEG_NOEGLE_UKENDT` ovenfor. Et uuid og en SHA-256 slås ikke op dér, så **hvert trin skal slå sin nøgle op** (opgave 6-9).
- **Kendte rester, som ikke lukkes:** tal i en kvittering er frie; en WARNING eller NOTICE fra et trin når klienten; en fejl formet som en kode
  (»ZIMBELORD_KVASTEBRO«) kan ikke skelnes fra en. Trin bør derfor kun rejse faste koder og aldrig skrive en NOTICE.
- **Når bogtekst slettes,** finder `bogtekst_element_noegler` nøglen efter trinnet, så payloaden i autorisationen dækkes. Et trin, hvis payload bærer bogens ord,
  skal derfor have postens, personaens eller fortolkningens nøgle i elementet eller øverst i payloaden (`record_key`, `persona_key`, `interpretation_key`).

- [x] Skriv `art_config`: hver ugyldig form afvises (ekstra nøgle, ukendt prædikat, bopæl, tom liste, dubletter); en profil uden nøglen har samme
      `profile_sha256` som før.
- [x] Skriv `art_grundlag`: hver af fejlkoderne ovenfor, med grundlag i hver status og med åben frist.
- [x] Skriv `art_bogtekst`: `ny` uden mærke afvises; `ny` med mærke går; `ingen` afviser INSERT i `source_record_occurrence`, `source_observation`,
      `source_observation_text`, `source_mention` og `source_persona` (`TILLAEG_NY_BOGTEKST`), fanget på skrivelisten.
- [x] Skriv `art_spaerrer`: alle andre skrivere i et tillæg, `tillaeg` i en almindelig import og et trin med åbent ændringssæt. Listen læses af
      `reimport_event_operation_check`, så en ny operation uden stillingtagen gør prøven rød.
- [x] Skriv `haendelse_uden_bogtekst`: en opdigtet tekst i payloaden findes ikke i `reimport_event`, og B1's prøver `register_daekker_katalog` og
      `register_faste_ord` er grønne.
- [x] Skriv `art_noegle`, `art_fremmede` og `art_fejltekst`: elementets form (fælles liste), skrivere uden for tillæggets elementer, hele livet fra skrevet til
      fortrudt med et tillæg oven på et tillæg, og at hverken fejl eller kvittering kan bære et navn.
- [x] Følg skabelonen for operationen. Kør `-v gruppe=art`. Før: `private.tillaeg_config_ok(jsonb) does
      not exist`, og en profil med nøglen bryder `reimport_writer_profile_config_valid`. Efter: `OK tillaeg-kerne: art (8)`. Kør de
      eksisterende importtests før og efter: samme svar.

### Opgave 5a: Kontrolsum og status (kan bygges før #901)

**Rammer i prod:** blokken `tillaeg-status`: to nye, læsende funktioner, ingen tabel, ingen ændret funktion. **Tilbage:** `DROP FUNCTION` for begge.
**Filer:** ret SQL-filerne og `ci.yml`; opret `tests/sql/test-tillaeg-kerne.sql`, `tests/sql/import-kontrol/tillaeg-fixture.sql` (en opdigtet slægt med
udgivet grundlagsimport, lukket frist, 6 døde og 4 nulevende personer, heraf én i to linjer, 3 familier, et gods, en organisation og et sted, plus én af
hver uden for målet), `tests/sql/test-tillaeg-kerne.sh` (kontrolsummen er ens i to baser med hver sin sortering, og grupperne på en frisk base),
`tests/sql/test-tillaeg-upgrade.sh`, `docs/runbooks/2026-12-26-tillaegskerne-ddl.md` og dens fortryd-fil og `tools/tillaeg-kerne-ddl/` (se opgave 12; her
kun med denne blok). `test-vielse-tekst-upgrade.sh` pensioneres, fordi dens blok ikke længere står sidst.

**Interfaces:**
- `p_maal jsonb`: `{"personer":[..],"familier":[..],"godser":[..],"organisationer":[..],"steder":[..],"fortolkninger":[uuid..]}`; sorteret, uden gentagelser,
  højst 5.000 pr. art og ikke tomt (`TILLAEG_MAAL_UGYLDIG`). `steder` er dem, et nyt faktum skal pege på. Serveren udvider selv med samme person-grupper,
  medlemmer og underliggende rækker; listen må ikke kunne gøre målet mindre end det, trinene rører. **Præciseret i bygningen:**
  - Alle seks nøgler skal være der, også som tomme lister, og ingen andre. »Ikke tomt« betyder, at ikke alle seks må være tomme. Fejlen siger hvilken liste,
    aldrig hvad der stod.
  - `fortolkninger` er `interpretation_key` (den i `tillaeg:accept:<interpretation_key>`) med små bogstaver, sorteret som tekst. De indgår kun gennem
    `p_maal`; de efterprøves først af `accept`.
  - Udvidelsen: ægtefællerne i en nævnt familie (en vielse flytter deres viste årstal); alle i samme `samme_som`-gruppe; alle disse personers familier med alle
    medlemsrækker; fakta på dem og på nævnte godser, organisationer og steder; forhold, hvor en person eller familie blandt dem er part, og nævnte
    godsers indbyrdes forhold (ingen fast rolle går mellem organisationer eller steder); påstande, citationer og konklusioner under det hele. Et barn i en nævnt familie og en fremmed ejer af et nævnt gods
    er ikke med, medmindre arket nævner dem.
  - Billeder og koordinater er ikke med: forhold, hvor en af parterne er `media`, og `lat`, `lon`, `koord_kilde`, `koord_sikkerhed` og `wikidata_qid` på et
    sted (de skrives altid sammen af `saet_stedkoordinat`). Et tillæg bruger dem ikke, og et nyt foto må ikke stoppe en udgivelse.
- `private.tillaeg_tilstand(p_maal jsonb, p_uden_import uuid) RETURNS jsonb STABLE`: `{"samlet":<sha>,"dele":{<tabel>:<sha>}}`; `samlet` er delene og `p_maal`
  selv. Dækker personer uden cachekolonner, fakta (også familiers), påstande, citationer, konklusioner, relationer, familier, medlemmer, godser,
  organisationer og steder. Afledte værdier er ikke med, for triggerne genberegner dem også for kendte personer: alle `cache`-kolonner i
  `private.creation_import_projektion()` og tabeller, hvor `private.creation_import_afledt_tabel` er sand. Tidszone og talformat låst som i
  `private.creation_import_after_sha`. `p_uden_import` udelader rækker, importen selv har indsat (og ikke selv slettet igen). En række, den kun har rettet,
  tæller med, og det gør andres rækker under importens egne også. `dele` har altid alle elleve nøgler. Der bruges ikke
  `reimport_canonical_json_sha256`: den sorterer efter basens egen sortering, og arket laves på en kopi. En ny kolonne i en af tabellerne er med af sig
  selv, så ark fra før den skal laves om. Funktionen afviser ikke id'er, der ikke findes: en sletning efter arket skal vise sig som en ny sum.
- `public.red_tillaeg_status(p_import_id uuid, p_maal jsonb DEFAULT NULL) RETURNS jsonb`: `{status, koersel, publiceret_at, tilstand}`; med `p_import_id` NULL
  kun `tilstand`. Kun redaktionen. 5b tilføjer `ark_sha256`. Uden `p_maal` er `tilstand` null; med begge er den uden importens egne rækker. Fejl:
  `TILLAEG_IMPORT_UKENDT`, og `TILLAEG_MAAL_UGYLDIG` også, når begge er NULL, eller når et id i målet ikke findes (med liste og id), så en slåfejl i arket
  ikke giver en sum, der ser rigtig ud. `REIMPORT_WRITER_ROLE_FORBIDDEN` for alle andre end redaktionen, som i importens øvrige funktioner.

- [ ] Skriv `tilstand_alle_arter`: én ændring ad gangen i hver af de elleve rækketyper ændrer `samlet` og netop den ene del; en ændring i visningscachen eller
      på en person uden for målet ændrer intet. Samme svar i to tidszoner.
- [ ] Skriv `tilstand_kolonner` (hver kolonne i de elleve tabeller tæller med, medmindre den er afledt eller står på prøvens liste over bevidst udeladte; en ny kolonne er dækket af sig selv) og
      `tilstand_tabeller` (en ny offentlig tabel gør prøven rød, til den er dækket eller udeladt med en grund).
- [ ] Skriv `tilstand_udvidelse`, `tilstand_uden_import` og `maal_ugyldig`, og sammenlign summen i to baser med hver sin sortering.
- [ ] Skriv `status_laesende`: gæst og medlem afvises; ukendt import giver fejl; kaldet skriver ingen række (`pg_stat_xact_user_tables`).
- [ ] Kør `-v gruppe=status`. Før: `red_tillaeg_status … does not exist`. Efter: `OK tillaeg-kerne: status (7)`.

### Opgave 5b: Lås, bevis og afslutning

**Rammer i prod:** én ny tabel (tom mellem udgivelser), to nye, valgfri kolonner på `creation_import_godkendelse`, en trigger på `creation_import` og to
offentlige funktioner. **Tilbage:** fjern triggeren først, derefter resten; kræver, at intet tillæg er udgivet.

**Interfaces:**
- `public.red_tillaeg_laas(p_import_id uuid, p_formaal text, p_profiler jsonb, p_maal jsonb, p_ark_sha256 text, p_tilstand jsonb) RETURNS jsonb`.
  Låser som i tabellen i »Låseformen«, prøver forudsætningerne igen og derefter kontrolsummen.
  - `p_profiler` er `[{"source_id":1,"profile_id":"…"}]`: profilen for hvert manifest i pakken, uden gentagelser; funktionen sorterer selv og finder selv
    grundlagets profiler. Listen gemmes i beviset. En profil er **ukendt**, når den ikke står i tillæggets `creation_import.profiles`. Rækken læses før P0 (uden
    lås) og igen efter P1; er importens eller grundlagets profiler ændret imens, stopper kaldet. `profile_sha256` prøves ikke her: `private.begin_import_kerne`
    sammenligner både id og sum for hver batch, og `TILLAEG_PROFIL_FREMMED` binder batchen til beviset.
  - `p_tilstand` er arkets hele svar, `{"samlet":…,"dele":{…}}`: af `samlet` alene kan funktionen ikke se, *hvad* der er ændret. `samlet` skal passe med
    `dele` og `p_maal`, så `dele` behøver ingen egen plads i godkendelsen.
  - `p_formaal` er `udgiv` eller `fortryd`. Ved `fortryd` udledes målet af importens egne rækker, og de tre sidste argumenter er NULL.
  - Fejl, før nogen lås tages: `TILLAEG_FORMAAL_UGYLDIG` (NULL eller andet end de to); `TILLAEG_PROFIL_UGYLDIG` (tom, ukendt, gentaget eller en anden kilde end
    importens; også når profilerne er ændret efter P1); `TILLAEG_ARGUMENT_UVENTET` (en af de tre sidste er ikke NULL ved `fortryd`);
    `TILLAEG_ARGUMENT_MANGLER` (en af dem er NULL, eller en sum er ikke 64 hextegn, ved `udgiv`); `TILLAEG_TILSTAND_UGYLDIG` (`samlet` passer ikke med `dele` og `p_maal`).
  - Fejl fra låsene: `TILLAEG_LAAS_OPTAGET` (55P03 og 40P01 inde i kaldet oversættes til den, så programmet prøver igen). DETAIL er det trin i
    »Låseformen«, der var optaget (`P0`, `P1a` … `P13` eller `MAAL`), aldrig et id eller en værdi; programmet skriver det ud for hvert forsøg. Derefter `TILLAEG_GRUNDLAG_AENDRET`
    (med hvilke dele, fx `fact` og `assertion`, aldrig værdier; en sum pr. række, så også id'erne kan nævnes, er en mulig udvidelse) og `TILLAEG_PERSON_I_ANDEN_IMPORT` (en målperson hører til en import med åben frist).
- `private.tillaeg_udgivelse(import_id uuid PRIMARY KEY, xid xid8, formaal text, profiler jsonb, maal jsonb, ark_sha256 text, tilstand jsonb,
  visning jsonb)`: beviset. Klasse
  `midlertidig`, mønster `private.bogtekst_tilladelse`. `visning` er en kontrolsum pr. målperson og felt (navn, titel, fødsel, død og **`visning_floruit`**),
  aldrig værdier. Udskudt vagt: findes rækken ved COMMIT, stopper den med `TILLAEG_UDGIVELSE_UFULDSTAENDIG`.
- `private.tillaeg_bevis(p_import_id uuid, p_formaal text) RETURNS private.tillaeg_udgivelse`: `TILLAEG_UDEN_LAAS`, når rækken mangler eller er fra en anden
  transaktion; `TILLAEG_PROFIL_FREMMED`, når den åbne batchs profil ikke er i beviset (så blev P4 taget efter P7). Alle trin i opgave 6-9 kalder den først.
- Blokken »GLOBAL LÅSEORDEN« i `schema.sql` får en linje om `red_tillaeg_laas`: `daa-reimport` først, derefter P1-P8 i blokkens orden. Løkken, der tager P0,
  skrives med `ORDER BY source_id, profile_id COLLATE "C"` og bindes i `P0_LOEKKER` i `laase_inventar`.
- Trigger `trg_tillaeg_status` på `creation_import`: et tillæg kan kun skifte til `skrevet`, `publiceret`, `skjult igen` eller `fortrudt` med et bevis fra
  denne transaktion (`TILLAEG_UDEN_LAAS`). Derfor rører kernen hverken `import_activate`, `import_hide` eller `import_reverse`.
- `public.red_tillaeg_afslut(p_import_id uuid) RETURNS jsonb`, som til sidst fjerner beviset. Den kræver:
  - status `publiceret` (udgiv) eller `fortrudt` (fortryd), aldrig andet (`TILLAEG_IKKE_FAERDIG`);
  - importens skriveliste har ingen rækker i `private.narrative_publication_event` (`TILLAEG_BIOGRAFI`). Et tillæg udgiver ingen biografier: skjulningen ville
    trække dem tilbage med nye id'er hver gang, og forventningen fra fortrydelsens prøvekørsel ville aldrig passe (forprøven i opgave 1);
  - den offentlige tilstand uden egne rækker er uændret (`TILLAEG_GRUNDLAG_ROERT`), og egne konklusioner står kun på egne fakta (`TILLAEG_KONKLUSION_FREMMED`;
    ellers ville `p_uden_import` skjule en ny konklusion på et gammelt faktum);
  - egne INSERT i klassen `slettes` ligger kun i tabeller, de brugte trin har i `tabeller`, plus afledte tabeller, og hvert eget faktums subjekt er i målet
    (`TILLAEG_SKRIVNING_UVENTET`). `creation_import_kontroller` fanger kun fremmede UPDATE og DELETE, ikke en INSERT for meget;
  - navn, titel, fødsel og død er som i `visning`: ved udgivelse må kun tomme felter være udfyldt, ved fortrydelse kun felter, tillægget selv udfyldte, være
    ændret (`TILLAEG_VISNING_AENDRET`). Undtagelse: titler godkendt på hvert sit kort (»Afgjort af projektejeren«). Floruit må flytte sig, men kun hos
    personer, der selv eller hvis familie har fået et eget faktum;
  - ingen egen vielse eller skilsmisse har tekst, objekt eller andet end en ren dato (`TILLAEG_VIELSE_TEKST`), og ingen ny række har typen bopæl.

  Afslutningen prøver ikke, om en værdi står ordret i forslaget; det gør trinnet og bindingen (af hensyn til 7b's læste værdier).

  Kvitteringen har antal pr. tabel og `visning_aendret: [{person_id, felt}]`, også for floruit, så redaktøren kan se, hvad læseren nu ser anderledes.
- **Bogtekst, skrivelisten ikke ser:** `citation.citat_tekst` må ved `ingen` være ny, men er kun udgave og side. Afslutningen kræver, at hver egen citation er præcis
  det, `citation_label_template` giver for forslagets sider (`TILLAEG_CITAT_TEKST`). `TILLAEG_NY_BOGTEKST` kan ikke dække det, for hvert trin skriver en citation.
  Sådan findes siden, som `fact_create` gør det: skrivelistens INSERT i `citation` → `citation.assertion_id` → den gældende række i
  `private.interpretation_promotion` (`target_type='assertion'`, `target_id` = påstanden, skrevet af denne import, `assertion_binding_current`) → dens fortolkning →
  `private.interpretation_observation` med `evidence_role='supporting'`, laveste `ordinal` → `source_observation.page_from`. Skabelonen er den i profilen for den batch,
  der skrev citationen (`creation_import_write.batch_id` → `reimport_batch.source_id/profile_id/profile_sha256` → `reimport_writer_profile.writer_config`). `side` skal
  være sidetallet, `citat_tekst` skabelonen med sidetallet i, og `source_id` importens kilde. **Uden en gældende binding, eller med mere end én, afvises citationen**
  med samme kode; alle kernens trin skriver netop én. 7b's `relation` binder til en relation og skal selv tilføje sin gren.
- `creation_import_godkendelse.ark_sha256` og `.tilstand_sha256`, begge `text NULL` med SHA-256-CHECK. `red_tillaeg_status` får `ark_sha256`.

- [ ] Skriv `laase_daekket`: for hver linje på opgave 1's liste 2 tager `red_tillaeg_laas` samme tabel med mindst samme styrke. En ny linje på listen uden en
      lås gør prøven rød.
- [ ] Skriv `laas_profiler`: P0 tages for pakkens og grundlagets profiler, sorteret sammen; `red_tillaeg_laas` tager låsene i samme orden som `ORDEN` i
      `laase_inventar` (aflæst i `pg_locks`, mens en anden forbindelse holder P0; resten aflæses efter kaldet). **Mens den venter på P0, må den
      kun holde andre P0-låse og læselåse (`AccessShareLock`), og ingen lås på `change_set`.** Nøglerne skal være de samme som fra
      `private.steder_struktur_laas` og `private.lock_reimport_writer`. Efter kaldet lykkes preflight, begyndelse, trin og finalize med `lock_timeout='1ms'`,
      også mens en redaktør venter på P1a. Hver fejlkode for argumenterne kommer, før nogen lås er taget (undtagen profiler ændret efter P1); og en batch med
      en profil uden for beviset afvises.
- [ ] Skriv `laas_optaget`: en anden forbindelse holder en person, et medlem, en konklusion, et gods, et sted, en fortolkning, en placering, en regellinje og
      en post (`source_record`), importrækken og hver af P1a-P4, én ad gangen, P8 delt ved `fortryd`, og `change_set` både efter en gemning og efter en ren
      læsning; hver giver `TILLAEG_LAAS_OPTAGET` på under 1 s med det rigtige DETAIL. `laas_udledt`: et alias, et familiefaktum og medlemmerne i målpersonens *andre* familier er
      låst uden at stå i `p_maal`.
- [ ] Skriv `tilstand_aendret_stopper`: en rettelse efter arket giver `TILLAEG_GRUNDLAG_AENDRET` med den rette del, `dele` fra et andet ark giver
      `TILLAEG_TILSTAND_UGYLDIG`, og alle tabeller er uændrede bagefter.
- [ ] Skriv `bevis_kraeves`: `red_import_skrevet`, aktivering og skjul uden bevis; COMMIT uden afslutning; bevis fra en anden transaktion.
- [ ] Skriv `afledt_er_ikke_aendring`: en kendt person, der er medlem af to linjer, får et faktum, og et par uden fødsel og død får en vielse;
      `slaegtsnavn_karantaene` og `visning_floruit` genberegnes, afslutningen er grøn, og begge ægtefæller står i `visning_aendret`.
- [ ] Skriv `afslut_fanger`: en direkte UPDATE af en konklusion, en ny konklusion på et gammelt faktum, en INSERT i en tabel, intet trin har registreret, et
      eget faktum på en person uden for målet, en ny adelstitel uden kort, en vielse med tekst, en citation
      med et andet ord end udgave og side, en citation uden binding (begge `TILLAEG_CITAT_TEKST`) og en publiceret biografi (`TILLAEG_BIOGRAFI`) giver hver sin kode.
      5b har ikke et rigtigt trin: prøven laver selv rækkerne med et prøvetrin i `private.tillaeg_trin()`, inde i en transaktion, som gruppen `art` gør
      (`pg_temp.ar_midt`). Rækkerne skal skrives **inde i trinnet**, så de er mærket: en umærket række i `slettes` stopper allerede ved batchens finalize med
      `TILLAEG_FREMMED_SKRIVNING` og når aldrig `TILLAEG_SKRIVNING_UVENTET`.
- [ ] Skriv `art_fremmede` om (den er grøn i dag og bliver rød af triggeren): »hele livet« sætter `status='skrevet'` direkte og udgiver, skjuler og fortryder uden
      bevis. Den skal i stedet kalde `red_tillaeg_laas` før og `red_tillaeg_afslut` efter hver udgivelse og fortrydelse. Se også efter andre prøver i gruppen
      `art`, der sætter `creation_import.status` på et tillæg.
- [ ] Kør `-v gruppe=udgivelse`. Før: `red_tillaeg_laas … does not exist`. Efter: `OK tillaeg-kerne: udgivelse (10)` (de to sidste er føjet til i opgave 10).

**Præciseret i bygningen**

- Beviset følger `bogtekst_tilladelse` i katalogerne og har både importfangst og TRUNCATE-vagt. Verify-enheden `creation-import-l0` kræver begge,
  også for `midlertidig`. De tre interfacefunktioner har private hjælpere til triggerne, måludvidelsen og bevisets opslag. Lås og kontrolsum bruger samme
  måludvidelse. Fortrydelse binder til den offentlige tilstand uden egne rækker og kan begynde med tomt offentligt mål for en ren forberedelse.
- Profilargumentet har ingen personanøgler. P6 låser derfor kildens poster samt importens narrativposter, og P9 låser kildens personas, relevante
  identiteter, placeringer, målets fortolkninger og profilens regellinjer. En ny familieoplysning kræver, at familien står i arkets egen liste,
  så begge partnere er med i låsen og visningsbeviset. Et nyt faktums sted skal stå på stedlisten.
- Låseliste 2 følger også klassiske operationer, der er spærret for tillæg, generiske triggere på billeder og formidling, narrative grene,
  nyskrevne batch-/auditrækker og koordinatgenopbygningens udskudte cache. `laase_daekket` binder de gennemgåede undtagelser til listens ordlyd.
  Koordinatgenopbygningen prøver selv sin advisory-lås ved COMMIT og kan falde tilbage på den beregnede visning. En ny linje uden en dækkende
  forlåsning bliver rød, også hvis nogen regenererer facit.
- Et nyt synligt titelfaktum kræver `maa_aendre_visning=true` i det konkrete `faktum`-elements autoriserede payload, også når titelfeltet var tomt.
  Ved fortrydelse gemmes id'et på det eget faktum, der faktisk leverede feltet. Bopæl giver `TILLAEG_SKRIVNING_UVENTET`. En vielse med kun sted
  må have NULL som `date_raw`. Citationskontrollen gælder også et tillæg, der selv har indlæst bogtekst.
- Opgraderingsprøvens trin 3 måler låse på tabeller, der fandtes før blokken. Første kørsel har desuden `ShareRowExclusiveLock` på
  `private.creation_import` og `AccessExclusiveLock` på `private.creation_import_godkendelse`. De tidligere verify-enheder genkender både den
  historiske og den nye krop, afhængigt af om 5b er lagt på. Den bundne sum for statusenheden er opdateret.

| Kontrol | Prøve, der bliver rød, hvis kontrollen fjernes |
|---|---|
| P0-sortering, første lås, genlæsning af begge importrækker og argumentfejl før ventetid | `laas_profiler`, som observerer P0 i `pg_locks`, ændrer hver profilliste under ventetiden og prøver ugyldige argumenter med en optaget P0 |
| Låsestyrke, NOWAIT, advisory-nøgler og låserækkefølge | `laase_daekket`, `laase_inventar_fanger`, `laas_optaget` og `laas_genindtraeden` |
| Udvidelse til alias, andre familier, deres medlemmer og fakta | `laas_udledt` i `laas_optaget` |
| Sammenhæng i arket, ændret grundlag og fremmed åben import | `tilstand_aendret_stopper` |
| Bevisets xid, formål, profilbinding før P4, rolle, statusguard, slutstatus og udskudt kontrol | `bevis_kraeves`, herunder COMMIT fra en anden forbindelse, og `art_fremmede` |
| Rettigheder, triggerdefinitioner, tabelklasse, hash-kolonner og funktionskroppe | Verify-enhederne `tillaeg-kerne` og `creation-import-l0`, samt `register_daekker_katalog` i bogtekstprøven |
| Uændret grundlag, konklusionen på eget faktum, egne mærkede tabeller, mål og bopæl | `afslut_fanger` |
| Cacheudfyldning, titel uden kort, floruit uden eget faktum og begge ægtefællers floruit | `afslut_fanger` og `afledt_er_ikke_aendring` |
| Vielses- og skilsmissetekst, citationens binding, skabelon og biografi | `afslut_fanger` og `citat_ok` |
| Optælling, slettet bevis, arksum i status og succesfuld fortrydelse | `afledt_er_ikke_aendring`, `laas_genindtraeden` og `art_fremmede` |


**Genkontrol af 5b**

- `red_tillaeg_laas` er første kald i en ny READ COMMITTED-transaktion. En tildelt xid eller enhver lås på `change_set`,
  også fra en ren læsning, giver `TILLAEG_ARGUMENT_UVENTET`. Forberedelse og udstedelse af eventuelle
  forhåndsautorisationer afsluttes i egne transaktioner. Ved udgivelse giver eksisterende egne `slettes`-rækker i den
  aktuelle kørsel `TILLAEG_ALLEREDE_SKREVET`. Dispatch kræver samme transaktions udgivelsesbevis, også ved replay.
- Optaget lås giver `TILLAEG_LAAS_OPTAGET` med SQLSTATE `55P03` og et fast låsetrin. Programmet ruller hele
  transaktionen tilbage og prøver igen på `55P03`, også når en lås fra et trin kommer sent. `laase_daekket`
  læser de gennemgåede, grupperede undtagelser i `tests/sql/tillaeg-laase-undtagelser.tsv`.
- Kontrollen slår egne id'er op på de typede primærnøgler og beregner citationsbindinger pr. påstand. Den ser også
  egne offentlige `skelet`-rækker og private `skelet`-rækker fra udgivelsestransaktionen eller et tillægstrin.
  Private forberedelsesrækker fra tidligere transaktioner er fortsat tilladt. Elementnøglen, hændelsens trin og trinnets tabelliste skal stemme sammen.
- Navnets visningsbevis dækker både navn, efternavn og fuldt navn. Citationens dato og kvalitet er NULL i kernen.
  Konklusionens `blaastemplet_af` er NULL (`TILLAEG_KONKLUSION_TEKST`). De klassiske importwritere med faste
  værdier er fortsat spærret for tillæg. Gæstereglen accepterer også `gregoriansk` og `juliansk`. Tillæggets
  vielses- og skilsmissepåstande kræver NULL i `calendar`.
- Fortrydelsens mål medtager egne familier og rækkerne bag egne påstande, også relationsendepunkter, når relationen
  omfattes af kontrolsummen. Manglende dækning giver `TILLAEG_FORTRYD_MAAL_MANGLER`,
  også ved udgivelsen, så et tillæg, der ikke kan fortrydes, aldrig udgives. Ren forberedelse uden et
  offentligt mål kan stadig fortrydes. Relationstrin skal udvide afslutningens mål-, påstands- og citationskontrol.
- Statusvagten ser på både den gamle og den nye profil ved en ændring og på den nye ved INSERT. `forberedt` kan
  fortsat oprettes. Rettighedsfilen kan køre inden 5b, så opgraderingen prøver den også på den tidligere base.


### Opgave 6: Trinnene `godkendelse` og `accept`, og dækning

Kald låsen først i udgivelsestransaktionen. Dispatch kræver bevis, også ved replay. Registrér godkendelsens egne
`skelet`-tabeller for trinnet. Hvis accept når `bogtekst_vaern_indsaet` med et narrativ-id, skal trinnet tage
`narrative FOR KEY SHARE NOWAIT` for de relevante rækker før indsættelsen.

**Rammer i prod:** ordet `forslag` i CHECK på `creation_import_disposition.art` og én krog i `import_daekning`. **Tilbage:** begge dele, så længe ingen række
har `art='forslag'`.

**Interfaces:**
- `tillaeg:godkendelse:<import_key>`, altid første element (`TILLAEG_GODKENDELSE_FOERST`). Payload `{ark_sha256, tilstand_sha256, afgoerelse_sha256, antal:
  {<prædikat>: n}, vielser_i_kilden: n|null, personer: [{persona_key, person_id}], dispositioner: [{noegle, praedikat, grund}]}`. Skriver én række i
  `creation_import_godkendelse`: `s3_pakke_sha256` og `s3_batch_ids` hentes af serveren fra grundlagets godkendelse, eller ved ny bogtekst fra tillæggets egne
  afsluttede forslagsbatches (pakkens sum er da `reimport_canonical_json_sha256` af de sorterede manifestsummer). De to første summer skal være bevisets
  (`TILLAEG_GODKENDELSE_AFVIGER`).
- **Koblingen persona → person** gemmes i den tabel, importen allerede har til det: `creation_import_disposition` med `art='identitet'`, `noegle=persona_key`,
  `person_id` og `vaerdi={"grundlag":"kendt_person"}`. Dagens regel (`check_import_regel`) slår op samme sted. Er personaen allerede
  koblet (`accepted`) til en anden person end kortets, stopper godkendelsen med `TILLAEG_PERSON_AFVIGER`; samme person er tilladt.
- Dispositioner af forslag: `art='forslag'`, nøgle `private.import_vielse_noegle(id)` (nøgle og værdiens sum, ingen tekst). Lukket grundliste i
  `private.tillaeg_grunde()`: `findes_i_forvejen`, `samme_som_andet_forslag`, `bliver_i_biografien`, `person_findes_i_forvejen`, `person_ukendt`,
  `ingen_familie_med_begge`, `ingen_dato_eller_sted`, `om_en_anden`, `indtastet_i_redaktionen`, `ikke_et_gods`, `intet_embede`, `afvist`.
- `tillaeg:accept:<interpretation_key>`, payload `{version, value_sha256}`: forslaget hører til godkendelsens batches (`TILLAEG_FORSLAG_FREMMED`), prædikatet
  er i profilen, version og sum er gældende (`TILLAEG_FORSLAG_AENDRET`). `proposed` accepteres med `private.decide_interpretation_core` og reglen
  `tillaeg-accept-v1`; `accepted` prøves på samme måde, skriver intet og kvitterer `genbrugt`; andet er `TILLAEG_FORSLAG_AFGJORT`.
  **`interpretation.value` bærer bogens ord.** Ved `ingen` må accepten kun lægge en ny version af et forslag, der findes i forvejen, med byte for byte samme `value`
  (`value_sha256`); en ny `interpretation_key` eller en ændret værdi afvises (`TILLAEG_FORSLAG_FREMMED`, `TILLAEG_FORSLAG_AENDRET`). Skrivelisten kan ikke afgøre
  det, for begge dele er en INSERT i `private.interpretation`.
- **Nøglen, i alle trin (opgave 6-9):** autorisationen har kun prøvet, at nøglen findes, eller at den er et id; en anden imports nøgle
  med samme kilde går altså igennem dér. Trinnet slår den op som sin egen slags og
  afviser den ellers med `TILLAEG_NOEGLE_UKENDT` uden DETAIL: `godkendelse` kræver, at nøglen er **importens egen** `import_key` (en anden imports eller en posts
  afvises), `person` en persona i importens kilde, `accept`, `faktum` og `vielse` en `interpretation_key` med en gældende version i importens kilde.
- **Kvitteringen, i alle trin:** feltet `status` skal være der (`private.tillaeg_kvittering_ok`), og kun ord og felter fra `private.tillaeg_kvittering_ord()` går.
  - `godkendelse`: `{"status":"skrevet","personer":n,"dispositioner":n,"afgoerelse_sha256":…}`. Godkendelsen har ikke et id; dens nøgle er import og kørsel.
  - `accept`: `{"status":"accepteret"|"genbrugt","interpretation_id":uuid,"version":n,"value_sha256":…}`. `interpretation_id` er den gældende versions.
- `private.tillaeg_daekning(p_import_id uuid) RETURNS TABLE(record_key text, art text, antal integer, daekket integer, hul integer)`: univers er alle gældende
  forslag i godkendelsens batches med profilens prædikater. Dækket er **mindst én** gældende binding skrevet af denne import **eller** en disposition, ikke
  begge. Et forslag, der giver flere rækker (to godser i samme sætning), tæller én gang: `antal` og `daekket` er forslag, aldrig skrevne rækker. Et
  tomt univers og et antal, der afviger fra `antal` eller `vielser_i_kilden`, er et hul.
- `private.import_daekning`: CTE'en `imp` udelader tillæg, og `tillaeg_daekning` lægges til med `UNION ALL`. `red_import_skrevet` er uændret.

- [ ] Skriv `godkendelse_grundlag` og `godkendelse_egne`: batchlisten er serverens; en batchliste, manifesttekst eller ukendt nøgle i payloaden afvises.
- [ ] Skriv `godkendelse_personer`: koblingen står som `identitet`-række med `person_id`; en almindelig import afviser grundlaget `kendt_person`.
- [ ] Skriv `accept_grundlag`, `accept_genbrug`: grundlagets forslag kan accepteres af tillægget, men stadig ikke af en almindelig import
      (`INTERPRETATION_ACCEPT_FREMMED`); et allerede accepteret giver ingen ny version, og med en ændret sum afvises det.
- [ ] Skriv `daekning_glemt_forslag` (`IMPORT_SKREVET_DAEKNING_MANGLER`), `daekning_tomt`, `daekning_dobbelt`, `daekning_antal`, `daekning_flere_raekker`
      (ét forslag, to bindinger, tæller én) og `daekning_almindelig_import_uaendret` (samme rækker som før på den eksisterende fixtur).
- [ ] Skriv `noegle_ukendt`: et uuid uden fortolkning, en posts nøgle som `accept`, og en anden imports og en posts nøgle som `godkendelse` giver
      `TILLAEG_NOEGLE_UKENDT`; fejlen nævner ikke nøglen, og intet er skrevet. Den anden import skal have samme kilde, ellers stopper den ved autorisationen.
- [ ] Skriv `art_liste_samlet`: CHECK'en har `forslag`, `vielse_konfidens` og `samme_person`. Samme påstand ind i verify-enheden, så den, der kommer sidst,
      opdager et tab.
- [ ] Kør `-v gruppe=godkendelse`. Før: `TILLAEG_TRIN_UKENDT`. Efter: `OK tillaeg-kerne: godkendelse (17)`.

**Præciseret i bygningen:**
- `private.tillaeg_forslag(p_kilde, p_batches, p_noegle)` er det ene sted, der finder et forslags gældende version og dets batch; accept og dækning bruger
  den begge. En fortolkning tæller kun, når dens første version er skrevet i en af godkendelsens batches.
- En binding dækker kun, når `assertion_binding_current` godtager den; det kræver bl.a., at fortolkningens persona har en accepteret identitet
  (trinnet `person`, opgave 7).
- Ved ny bogtekst er godkendelsens batches **alle** importens afsluttede forslagsbatches, uanset kørsel, ligesom i den almindelige godkendelse. Forslagene
  overlever en fortrydelse og kan ikke skrives igen; med et kørselsfilter kunne tillægget ikke udgives igen, eller gamle forslag forsvandt uset.
- Accept af et forslag, som samme godkendelse har afvist, giver `TILLAEG_FORSLAG_AFGJORT`.
- Reglens navn `tillaeg-accept-v1` står i `private.bogtekst_faste_ord()`, så en senere sletning af bogens tekst ikke dækker det.
- **Til opgave 7:** godkendelsen kan koble en persona til en anden person end den, dens accepterede identitet peger på. Trinnet `person` skal sammenligne dem.
- `import_daekning` kan nu give `IMPORT_SKREVET_DAEKNING_MANGLER` før låsekontrollen i `red_import_skrevet`. Prøvegruppen `udgivelse` har ingen forslag og slår
  derfor dækningen fra i sin egen base; den rigtige dækning prøves i `godkendelse`.
- Verify-enheden sammenligner trinfunktionernes argumenttyper som oid. Teksten fra `pg_get_function_identity_arguments` skifter med søgestien, og fejlen
  kunne først ses, da dispatchtabellen fik sine første linjer.

### Opgave 7: Trinnet `person` (bindingen `kendt_person`)

Brug samme udgivelsesbevis som de andre trin og hold dig inden for det låste mål. Hvis et nyt trin indsætter en
relation, tager det selv `daa-postmarkering` eksklusivt med try før INSERT og tilføjer relationens egen gren i
afslutningskontrollen.

Bruges af listerne, hvis bogposter er nye; 7b's personas er bundet af grundlaget. **Rammer i prod:** en ny regel i `check_import_regel` gennem én krog.
**Tilbage:** krogen fjernes; ingen import har brugt reglen.

**Interfaces:**
- Element `tillaeg:person:<persona_key>`, payload `{"person_id": bigint}`, som skal være godkendelsens (`TILLAEG_PERSON_AFVIGER`). Kvittering
  `{"status":"skrevet"|"genbrugt","person_id":…,"identitet":"oprettet"|"findes"}`; `genbrugt` følger med `findes`. Tabeller: `source_persona_identity` og `source_persona_identity_event`.
- `private.check_tillaeg_regel(p_source_persona_id uuid, p_person_id bigint, p_expected_version integer, p_evidence jsonb) RETURNS void`; regel
  `tillaeg-kendt-person-v1`. Skrivningen sker med `private.decide_source_persona_identity(…, 'import_regel')`.
- `private.tillaeg_person_ok(p_import_id uuid, p_person_id bigint) RETURNS void`: findes og er ikke kladde (`TILLAEG_PERSON_UKENDT`), er gruppens kanoniske
  række (`TILLAEG_PERSON_ALIAS`), står i beviset (`TILLAEG_UDEN_FOR_MAAL`). **Med grundlag:** oprettet af grundlaget og `levende=false` i skriveøjeblikket
  (`TILLAEG_PERSON_FREMMED`, `TILLAEG_PERSON_IKKE_AFDOED`). **Uden grundlag:** må være levende eller privat; `levende` og `privat` læses, men skrives aldrig,
  og der kræves intet dødsbevis. Alle senere trin kalder den.

- [x] Skriv `kendt_person`: hver fejlkode; en levende person kan bindes uden grundlag og ikke med; to personas i samme liste til samme person afvises
      (`TILLAEG_PERSON_DOBBELT`); en persona fra en anden import afvises; et tidligere »ikke samme person« respekteres;
      en posts nøgle i stedet for en personas giver `TILLAEG_NOEGLE_UKENDT`.
- [x] Skriv `kendt_person_synlighed`: `staged`, `levende`, `privat` og alle visningsfelter er uændrede; fejlteksten indeholder ikke navnet.
- [ ] Kør `-v gruppe=person`. Før: `TILLAEG_TRIN_UKENDT`. Efter: `OK tillaeg-kerne: person (2)`, og de eksisterende identitetsprøver er grønne.

**Præciseret i bygningen:**

- Kun en persona, som tillægget selv har indsat, kan køres gennem persontrinnet. Et grundlags personaer er allerede bundet og bruges direkte af de senere trin.
  Trinnet opretter kun version 1. Enhver tilstand, der ikke er en accepteret identitet på præcis den godkendte person, spærrer.
- Fangsten bruger tabellernes almindelige klasse `slettes` for tillæggets nye identitet og hændelse. Begge slettes ved fortrydelse. En redaktionel ændring i
  identiteten giver `INDHOLD_AENDRET`. Efter genåbning kan kørsel 2 godkendes med et nyt ark og binde personaerne til andre personer.
- Dubletkontrollen omfatter hele målets `samme_som`-gruppe. En anden persona fra samme import kan allerede være bundet til et id, der siden er blevet alias
  for det kanoniske mål.
- Hændelse, skriveliste og genafspilning bruger samme rå elementnøgle som autorisationen. Persontrinnets fejl udelader elementnøglen fra DETAIL og bevarer
  SQLSTATE. Identitetshændelsen har faste regelfelter, id'er og tekniske tidsstempler. For tillægsreglen gemmes aktørens id også i navnefeltet efter kravet
  om, at egne hændelser kun bærer id'er og faste metadata. De almindelige regler gemmer stadig aktørens navn.
- Forlåsningen tager i P9 også tabellåsene til personaens omtaler, de to identitetstabeller og transaktionens eget koordinatmærke, alle med NOWAIT. Den
  almindelige, udskudte genopbygning af koordinatcachen prøver stadig sin advisory-lås ved COMMIT. Personer, deres familier og medlemmer er allerede
  dækket i P11–P12.

Prøver, der bliver røde ved fjernelse af en kontrol:

| Kontrol | Isoleret prøve |
|---|---|
| Udgivelsesbevis og godkendelse i den aktuelle kørsel | Gyldigt element uden låsekald, person før godkendelse og person først i kørsel 2 |
| Personanøglen findes i kilden, og personaen er importens egen | Postnøgle, ukendt UUID, fremmed persona både med og uden accepteret identitet på det rigtige mål |
| Payloadens lukkede form, type, heltal og område | Direkte kald med JSON-scalar/array og autoriserede objekter med manglende, ekstra, null, tekst, decimal eller for stort id |
| Kortets persona, import, kørsel, mål, grundlag og pakkesum | En anden personas kort på samme person, et kort fra kørsel 1 i kørsel 2, et kort fra en anden import, afvigende person-id, manglende kort, forkert grundlag og forkert pakkesum |
| Personen findes, er udgivet, kanonisk og nævnt i beviset | Manglende person, kladde, eksplicit nævnt alias og gyldig person uden for målet. Direkte kontrol af en person med en anden personrelation, som fortsat kan bindes |
| Grundlagets ophav og dødsstatus | Afdød fra grundlaget kan bindes. Levende og uafklaret fra grundlaget samt afdød oprettet af en anden import afvises |
| To personas i samme `samme_som`-gruppe eller to kort på samme persona | Begge arkdubletter afvises i godkendelsen. Et enkelt kort til Gro afvises, når en anden af importens personas allerede er bundet til Eva, som er blevet Gro-alias |
| Gammel identitetsafgørelse | Tidligere »ikke samme« og accept på anden person spærrer. Menneskelig accept på samme person genbruges med én uændret hændelse |
| Fælles regels oprindelse, status, version, batch og mærke | Direkte regelkald med ellers gyldigt bevis. Én ændring i hvert forsøg, inkl. batch i anden transaktion eller kørsel, hver af de to afslutningsmarkører og almindelig import |
| Identitet og revisionsspor | Eksakte kvitteringer, rå nøgle i hændelse og skriveliste, intern genafspilning og fælles replay, aktør-id for tillægsreglen, aktørnavn for almindelig regel, eksakt evidens og bevaret regelord |
| Fejl fra persontrinnet | Prøvetrinnet rejser 22007 og 55P03. En ukendt fejl bliver `TILLAEG_TRIN_FEJL` med tilstanden i DETAIL, en låsefejl beholder 55P03. Skriveren bruger faste koder og udelader nøglen fra DETAIL |
| Fortrydelse og nyt ark | Begge identitetsrækker har klassen `slettes`. Efter fortrydelse er person- og identitetsrækker som før. I kørsel 2 bindes `tp-levende` til Finn og `tp-nyt-kort` til Eva. Redaktionel ændring af identiteten giver `INDHOLD_AENDRET` |
| Låse og skriveomfang | `laas_optaget` holder hver af de nye tabellåse særskilt fra en anden forbindelse. Personprøven kører med 1 ms låsetid, sammenligner hele personrækken og måler 130 nye bindinger |
| Migration og rettigheder | Upgrade-prøven sammenligner de fælles erstatninger med schema, kører blokken to gange og prøver persontrinnet på den opgraderede base. Verify kontrollerer funktionernes kroppe og EXECUTE |

### Opgave 8: Trinnet `faktum`

Brug udgivelsesbeviset fra transaktionens første kald. Titlens eget kort skal navngive personen, og hændelsen
skal være fra `faktum` med `maa_aendre_visning=true`. Skriv NULL i citationens dato/kvalitet og konklusionens
`blaastemplet_af`.

**Rammer i prod:** en ny privat funktion og en linje i `tillaeg_trin()`. **Tilbage:** fjern linjen.

**Interfaces:**
- `tillaeg:faktum:<interpretation_key>`, payload `{person_id, rule, udfald: "nyt"|"paastand", fact_id: bigint|null, date_min, date_max, date_qualifier,
  date_certainty, date_regel, maa_aendre_visning: boolean}`. Datofelterne er NULL for tekstfakta.
- **Kernen skriver altid hele forslagets værdi**, i `vaerdi_tekst` for tekst og i `date_raw` for dato. Serveren henter den selv; payloaden må ikke bære den,
  og der er ingen positioner. `binding_value_matches` godkender kun hele værdien; et udsnit ville aldrig blive en gældende binding. En dato skal være en ren
  dato (`TILLAEG_DATO_UGYLDIG`); dato og sted i ét stykke er 7b's udvidelse.
- `nyt`: faktum, påstand (`uforanderlig=true`), citation og egen konklusion (`afklaret`). For typer med én værdi må der ikke findes et faktum af typen i hele
  samme person-gruppen, heller ikke tilbagetrukket (`TILLAEG_FAKTUM_FINDES`). `private.tillaeg_fakta_flere()` er listen over typer, der må have flere; kernen:
  `titel`, `erhverv`. 7b føjer til.
- `paastand`: påstand og citation på det udpegede faktum, **ingen** konklusion. Faktaet har rigtig type, én afklaret konklusion (`TILLAEG_FAKTUM_MAAL`) og
  står på den kanoniske person. Står det på en anden række i gruppen, kan det ikke bindes, for reglen kræver præcis den kanoniske person; så er det
  `TILLAEG_FAKTUM_ALIAS`, og arket viser et kort.
- Citation: profilens `citation_label_template` og bogens sidetal; `citat_tekst` er udgave og side, aldrig bogens ord.
- Bindingen skrives gennem `validate_interpretation_promotion_items` og skal være gældende bagefter (`TILLAEG_BINDING`).
- Kvittering `{"status":"skrevet",udfald, fact_id, assertion_id, citation_id, promotion_id, conclusion_id|null}`. Tabeller (også for `vielse`): `fact`, `assertion`, `citation`, `conclusion`,
  `private.interpretation_promotion`.

- [ ] Skriv `faktum_nyt`, `faktum_paastand` (konklusionen er byte for byte den samme), `faktum_findes` (på et alias og tilbagetrukket), `faktum_flere` (to
      erhverv på én person; samme forslag to gange er ét), `faktum_dato` og, i
      `faktum_nyt`, en ukendt nøgle (`TILLAEG_NOEGLE_UKENDT`).
- [ ] Skriv `faktum_paastand_alias`: et faktum på en alias-række giver `TILLAEG_FAKTUM_ALIAS`, og intet er skrevet.
- [ ] Skriv `faktum_hele_vaerdien`: et forslag, hvis værdi kun er en del af den støttende klausul, skrives og bindes; `char_from` i payloaden afvises.
- [ ] Skriv `faktum_visning`: en ny adelstitel med `maa_aendre_visning` ændrer visningen og går igennem; efter fortrydelse er den gamle tilbage.
- [ ] Skriv `faktum_levende_skiftet`: `levende` sættes til ukendt efter arket; med grundlag stopper det ved kontrolsummen eller i trinnet.
- [ ] Skriv `faktum_uden_ord`: bogens ord findes i påstanden og intet andet nyt sted (hændelse, citat, fejltekst). Kør B1's `ingen_steder`, `kun_planen` og
      `de_andre` med den nye skriver i B1's fixtur `tests/sql/fixtures/bogtekst.sql`, og at et dækket forslag gør bindingen ikke-gældende.
- [ ] Mål `faktum_varighed` lokalt: et opdigtet tillæg med 800 oplysninger på 137 personer, fra `red_tillaeg_laas` til gemt udgivelse. Under 20 s. Mål også 200
      oplysninger: tiden pr. oplysning må ved 800 højst være 1,5 gange den ved 200. Over: stop, og find ud af, hvor tiden går.
- [ ] Kør `-v gruppe=faktum`. Efter: `OK tillaeg-kerne: faktum (10)`, `VARIGHED faktum: <n> s` og `VARIGHED faktum, 200 oplysninger: <n> s`.
- [ ] Kør `-v gruppe=binding`: bindingstjekket svarer som den gamle udgave, og de to kataloger har samme rækker i samme rækkefølge. Efter:
      `OK tillaeg-kerne: binding (3)`.

**Præciseret i bygningen:**

- Kravet om tid er, at redaktionen højst er spærret i 20 s. Planen målte det først på 1.400 oplysninger, og det tal var et opdigtet loft. Den største rigtige
  liste har 416 oplysninger på 91 personer, og 7b's ark har 192. Derfor måles 800 på 137 personer, næsten det dobbelte af den største, og programmet afviser
  flere end 800 (opgave 11a). Grænsen på 20 s er den samme. Prøven på 200 viser, at tiden følger antallet og ikke vokser hurtigere.
- Tre fælles funktioner er skrevet om fra sql til plpgsql i tillægsblokken: `assertion_binding_current`, `creation_import_tabelklasse` og
  `creation_import_projektion`. De svarer det samme. Som sql blev de planlagt forfra ved hvert element, fordi hvert trin er en deltransaktion.
- Krogen `family_event_binding_ok` får også en ny krop i blokken, med samme svar: hver række slås op på sin egen nøgle, og betingelserne prøves bagefter. I én
  samlet forespørgsel kunne planen fra en base med lidt data gå gennem alle vielser for hver binding (målt: 7.810 sammenligninger for 20 bindinger ved 400
  vielser, nu 20). Det hjalp ikke at låse påstanden og fortolkningen fast som konstanter, for planen kan stadig begynde med alle vielser. En ny krog skal bygges ens.
- Trinnet kræver en acceptkvittering for den gældende version fra samme kørsel og udgivelsestransaktion. I kørsel 2 bruges accepttrinnets `genbrugt`.
  Samme element i samme batch afspilles fra den gemte kvittering. En anden batch med en allerede gældende binding får `TILLAEG_FORSLAG_DAEKKET`.
- En afvisning giver `TILLAEG_FORSLAG_AFVIST`. En anden disposition, en dækket værdi eller en gældende binding giver `TILLAEG_FORSLAG_DAEKKET`.
  Et forslag uden for godkendelsens S3-batches eller med en støtteobservation fra en anden post giver `TILLAEG_FORSLAG_FREMMED`. Alle
  støtteobservationer skal være forankret til den ene post, personaens primære omtaler udpeger. Kontekstobservationer bruges ikke til citationens side.
- `rule` er nøglen på den aktive bindingsregel, og serveren finder dens version. Datofelterne er obligatoriske JSON-nøgler med null for tekst.
  Datoer bruger `datolaesning-v1`, mindst én gyldig ISO-grænse og samme kvalifikatorer som rygradens faktaskriver. Hele datoværdien skal bestå
  `er_kun_dato` og skrives ordret i `date_raw`. Rygradens rå `f.` og `†` kræver således et forslag med ren dato. Parrets markører hører til familiefakta.
- Det særskilte titelkort er det autoriserede faktumelement med personens id og `maa_aendre_visning=true`. Der skal også være et identitetskort for
  præcis personaen og personen i samme godkendelse. Kravet gælder ethvert nyt titelfaktum, der bliver valgt til visningen, også når titelfeltet var tomt.
- Ved `nyt` sammenlignes hele personrækken før og efter. En ændring af `levende`, `privat`, `staged` eller en anden lagret personkolonne giver
  `TILLAEG_PERSON_AENDRET`. De gældende triggere sætter ingen af de tre flag, heller ikke ved død. En simuleret trigger prøver hvert flag.
  `paastand` kræver også uændret personrække ved `maa_aendre_visning=true`. En ny fødsel eller død må fjerne floruit, når livsdatoen fra netop dette kald udfylder visningen.
- Den eksisterende cachetrigger kan opdatere efternavnskarantænens tidsstempel. Hvor den ændrer en karantænerække, afvises trinnet med
  `TILLAEG_FAKTUM_KARANTAENE`, så fortrydelse ikke skal genskabe et tidligere tidsstempel. Her har kravet om fuld rundtur forrang for 5b's generelle
  tilladelse til at genberegne denne afledte tabel.
- B1 kan maske både kildeværdi og påstand til lige mange sorte tegn. Den fælles `assertion_binding_current` får i tillægsblokken en ekstra betingelse
  alene for promotioner mærket med `operation=tillaeg`. Mærket er et eksisterende fast ord. Bogtekstsletningen og de øvrige promotioners vilkår følger
  deres hidtidige kode. Opgraderingsprøven kræver erstatningen i blokken.
- Låsekaldet tager læselåse på omtalernes og ankrenes tabeller i P9 og skrivelåse på promotion i P9, person i P11 og fakta, evidens samt
  efternavnskarantæne i MAAL. Eksisterende personer, deres fakta og konklusioner er allerede rækkelåst. Nyt faktum og ny påstand er egne rækker,
  og validatoren bruger læsevejen. Den generiske mediegren i polymorftriggeren kan ikke nås fra disse INSERT.

Prøver, der bliver røde ved fjernelse af en kontrol:

| Kontrol | Isoleret prøve |
|---|---|
| Udgivelsesbevis, kendt fortolkning og låst mål | Direkte kald uden bevis, ukendt UUID og ellers gyldigt, accepteret forslag fjernet fra bevisets mål efter accept. |
| Payloadens lukkede form, typer og område | Hver manglende nøgle, ekstra `char_from`, tekst, null, decimal og overløb som person-id, forkert udfald eller faktum-id og andet end JSON-boolean som visningsflag. |
| Godkendelsens pakke og accept af den aktuelle version | Et forslag før godkendelse, et forslag fra en anden batch i samme kilde, et proposed forslag, og kørsel 2 før godkendelse samt efter godkendelse men før genbrugt accept. |
| Afvist, disponeret, dækket eller allerede bundet | Særskilte forsøg med afvisningsdisposition, afvist status, anden disposition, dækket værdi og gentagelse i anden batch. Samme batch må stadig returnere den samme kvittering. |
| Identitet, person og post | Forkert person-id, en afvist identitet, en identitet der peger på en kladde eller et alias, samme kildes anden post, en persona med to primære poster, og ukendt dødsstatus med grundlag både før og efter en frisk låsesum. |
| Aktiv regel, hel værdi og ren dato | En anden aktiv regel, en objektværdi, en hel delværdi fra B1's større klausul, dato med sted eller livs- og parmarkører, kalenderugyldig og omvendt grænse, to null-grænser, forkert regel, kvalifikator eller sikkerhed og et datofelt på tekstfakta. |
| Entydigt nyt faktum og korrekt påstandsmål | En tilbagetrukket forekomst alene på et alias, nyt erhverv trods eksisterende erhverv, alias som påstandsmål, manglende eller fremmed faktum, og faktum uden afklaret konklusion. Hel tur med en relation og et faktum med samme id. |
| Citation og gældende promotion | En kontekstobservation uden støtte giver ingen side. Validatoren og bindingens efterkontrol byttes hver for sig ud i rullede prøver med et afslag. Den positive tur kontrollerer kilden, siden, etiketten, de tomme revisionsfelter, påstandens ord og den præcise hændelse. |
| Personrække, titel og livsdato | Særskilte forsøg med triggerændring af hvert flag og et andet personfelt, regenereret karantæne, titel uden flag eller personkort, uautoriseret fødselsvisning og autoriseret fødsel, der også ville nulstille en forældet navnevisning. Rundturen sammenligner rækker og visning efter fortrydelse. |
| Dækning og genudgivelse | B1's `ingen_steder`, `kun_planen` og `de_andre` med den rigtige faktaskriver. En særskilt prøve dækker de to værdier ens og kræver en ikke-gældende binding. |
| Målets konklusion | `omstridt`, `tilbagetrukket` og en valgt påstand, der hører til et andet faktum. |
| Titelkortet | Kortet ændret i én egenskab ad gangen: persona, person, kørsel, pakkesum og grundlag. Person er også sikret af godkendelsen, som afviser et kort, der modsiger personaens kobling. |
| Kvitteringens version, tom værdi, side og kalender | En nyere accepteret version uden egen kvittering, tom tekst og tekst af mellemrum, siden fra den første støtte efter ordinal, og `calendar` NULL på tekst. |
| Forældet visning | Fødsel, død og aktiv periode hver for sig og visningsflaget ved en påstand. Fødsel og død stopper i dag allerede ved `TILLAEG_FAKTUM_FINDES`; prøven åbner listen over typer med flere værdier. |
| Tekstregel for bopæl | Ingen isoleret prøve: `interpretation_promotion_rule_mode_check` tillader ikke en sådan regel. Prøven bliver rød, hvis tabellen åbnes for den. |
| Lås, rettigheder og varighed | `laas_optaget` tager de nye tabellåse én ad gangen fra en anden forbindelse. Verify kontrollerer de private funktioner og dispatchtabellen. Faktumgruppen prøver begge ture med 1 ms låsetid og måler 200 og 800 nye fakta på 137 personer fra låsekald til gemt udgivelse. |
| Bindingstjekkets og katalogernes svar | Gruppen `binding`: de to gamle kroppe ordret som facit, 127 afvigelser med én ændret betingelse ad gangen på fire slags bindinger, alle bindinger i basen, antallet af sammenligninger i en base med mange vielser, og katalogernes liste kørt som sql række for række, med faste antal (118 og 41) og en sum af rækkerne i rækkefølge. |

### Opgave 9: Trinnet `vielse`

Brug udgivelsesbeviset fra transaktionens første kald. Sæt `calendar` udtrykkeligt til NULL, også ved en ren
dato, fordi tabellens standard er `gregoriansk`. Citation og konklusion følger 5b's NULL-regler.

Kun dato og sted. Det afviger fra 7b-specens afsnit 6.3: bindingen sammenligner ikke objektets tekst, kun datoudsnittet. **Rammer i prod:** som opgave 8.
**Tilbage:** fjern linjen i `tillaeg_trin()`.

**Interfaces:**
- `tillaeg:vielse:<interpretation_key>`, payload `{family_id, bevis: {"art":"persona","persona_id":uuid} | {"art":"familiebinding", "promotion_id":uuid, "persona_id":uuid},
  dato: {char_from, char_to, date_min, date_max, date_qualifier, date_certainty, date_regel}|null, sted_id: bigint|null}`. Faktatypen følger prædikatet
  (`event.marriage`, `event.divorce`). Ingen anden nøgle er tilladt. Serveren klipper med `tillaeg_udsnit`.
- Serveren finder selv parterne: bogpostens person gennem dens identitet og ægtefællen gennem den anden persona eller grundlagets gældende familiebinding.
  I begge slags bevis er `persona_id` den anden parts persona; ved en familiebinding er det den, som bindingen selv nævner (`TILLAEG_VIELSE_FAMILIE`).
  Begge består `tillaeg_person_ok`; netop én familie har dem som partnere, og det er `family_id` (`TILLAEG_VIELSE_FAMILIE`).
- Findes der et faktum af typen på familien i nogen tilstand, afvises det (`TILLAEG_FAKTUM_FINDES`); en ny påstand på en eksisterende vielse er altid et kort
  i arket. Kontrollen gælder også en familie mellem de to parters dubletter (hele `samme_som`-gruppen for begge, som i `faktum`).
- Mindst dato eller sted (`TILLAEG_VIELSE_TOM`). `er_kun_dato(date_raw)` er sand (`TILLAEG_VIELSE_DATO_UGYLDIG`). Steder skrives kun som `fact.sted_id` til et
  sted, der findes og står i målet (`TILLAEG_STED_UKENDT`); teksten om stedet skrives ingen steder.
- Skriver faktum på familien, påstand med `vaerdi_tekst` og `objekt_id` NULL, citation, konklusion og bindingen direkte (som `family_marriage`), og kræver
  `family_event_binding_ok`.
- Kvittering `{"status":"skrevet",family_id, fact_id, assertion_id, citation_id, promotion_id, conclusion_id, sted_id|null}`.
- For listerne står `event.divorce` ikke i profilen: en skilsmisse er kun kontrol og bliver et kort (spec T4). 7b bruger den for døde.

**Når nogen senere retter bogens tekst.** `write_source_text_revision` kender vielsesbindingen gennem `assertion_binding_current`, kræver den nævnt i
`expected_binding_loss`, forælder fortolkningen og skriver nye klausuler. Faktum, påstand og konklusion røres ikke, og afstemningens `tilbagetrukket` er kun
en kvittering. Vielsen bliver stående og kan ses, og der skal ingen ny vej til. Kun en binding til den nye ordlyd ville kræve en lille genbindingsfunktion.
Den bygges ikke nu; vielser vises alligevel uden link til bogposten.

- [ ] Skriv `vielse_ny`, `vielse_skilsmisse`, `vielse_kun_sted`, `vielse_findes`, `vielse_familie` (ingen familie; to familier; kun den ene bundet; ægtefællen
      levende med grundlag). I `vielse_ny` også en ukendt nøgle (`TILLAEG_NOEGLE_UKENDT`).
- [ ] Skriv `vielse_kun_dato_og_sted`: hvert afvist eksempel i datofixturen (undtagen NULL og tom) giver `TILLAEG_VIELSE_DATO_UGYLDIG`; `vaerdi_tekst`,
      `objekt_id`, `tekst` og `sted` som ekstra nøgler afvises; fejlteksten gentager ikke inputtet.
- [ ] Skriv `vielse_synlighed`: et par med en levende part kan ikke ses af en gæst; et par af døde kan (`tests/sql/test-vielse-synlighed.sql` er grøn
      uændret).
- [ ] Skriv `vielse_ocr_rettelse`: `red_ret_ocr_paastand` når i dag kun fakta på personer og giver `PAASTAND_DRIFT` på en vielse; rækken er uændret. Sættes
      `date_raw` til andet end en ren dato direkte i testbasen, er bindingen ikke gældende, og verify-enheden er rød.
- [ ] Skriv `tekstrettelse_med_vielse`: uden bindingen i `expected_binding_loss` afvises rettelsen; med den lykkes både rettelse og afstemning. Bagefter er
      faktum, påstand, citation og konklusion byte for byte de samme, en gæst ser vielsen som før, og kun bindingen er ophørt.
- [ ] Kør `-v gruppe=vielse`. Efter: `OK tillaeg-kerne: vielse (10)`.

**Præciseret i bygningen:**

- Vielsen har samme krav som faktum om S3-oprindelse, disposition og acceptkvittering for den gældende version i denne udgivelsestransaktion. Vielsen
  slår selv den første fortolkningsversion og dens skrivelinje op. Faktum har fortsat sin hidtidige kontrol. Primære omtaler skal udpege én post, og alle
  støtteobservationer skal være forankret til den. Sidetallet kommer fra første støtteobservation.
- En anden persona skal have en accepteret identitet i samme kilde. En familiebinding skal være grundlagets egen strukturelle vielsesbinding, fortsat gælde
  og pege på samme familie med bogpostens kanoniske person som en af parterne. Begge kanoniske personer, familien, forslaget og et eventuelt sted skal stå udtrykkeligt i låsemålet.
  Der søges efter dubletfamilier også uden for målet. Samme batch afspiller den lagrede kvittering. En ny batch med samme forslag eller med et andet forslag
  på samme familie og type får henholdsvis `TILLAEG_FORSLAG_DAEKKET` og `TILLAEG_FAKTUM_FINDES`.
- **Dubletter.** Har den ene part en dublet, og har dublettens familie med den samme ægtefælle allerede vielsen, ville trinnet ellers skrive den en gang
  til, og siden ville vise to ens vielser. Trinnet leder derfor efter hændelsen på hver familie, hvor en fra personens gruppe og en fra ægtefællens gruppe
  begge er partnere. Et andet ægteskab rammes ikke, heller ikke når den ene part er den samme. Låsemålet er ikke udvidet: `tillaeg_maalraekker` lukker
  allerede personerne over `samme_som` og tager alle deres familier og fakta med i både låsen og kontrolsummen, og det prøves fra en anden forbindelse.
- Datoudsnittet klippes med den fælles ordgrænsefunktion, og fejl på klip eller dato bruger samme faste kode. Fortolkningens `raw` må højst have 512 tegn
  af hensyn til bindingstjekket. En eventuel dato bærer godkendte ISO-grænser og `datolaesning-v1`, som i faktum. Kun de eksisterende regler
  `event-marriage-v1` og `event-divorce-v1` bruges. En promotion bærer operationsordet `tillaeg` og batchens id.
- `visning_floruit` er afledt af familiens konklusioner og må derfor flytte sig, uanset om påstanden kom fra et tillæg (invariant 4). Den genberegnes af
  den fælles funktion, som er uændret, og kun for et par uden levende part og uden livsdatoer. Så står begge ægtefæller i `visning_aendret`, både ved
  udgivelse og ved fortrydelse, som fører floruit tilbage. Trinnet sammenligner begge personrækker før og efter uden den kolonne og stopper med
  `TILLAEG_PERSON_AENDRET`, hvis noget andet er ændret.
- »Slet helt« af den ene ægtefælle blev spærret af den andens tillægspromotion (S39b, `anden_promotion`), fordi B55b kun lader en imports promotion på selve
  familien vige, og tillægget binder til en påstand på familiens faktum. Det ville også ramme en levende, der beder om at blive slettet. To fælles
  funktioner er derfor rettet: planen `private.person_purge_plan_fra_historik` og vagten `private.person_purge_tilladt`. Planen alene er ikke nok: så siger
  forhåndsvisningen ja, og sletningen fejler med `EVIDENCE_APPEND_ONLY`. Begge spørger hjælperen `private.tillaeg_vielse_promotion`, så betingelsen er den
  samme: promotionens INSERT står på et tillægs skriveliste, `evidence.operation` er `tillaeg`, og målet er en påstand om vielse eller skilsmisse på en
  familie. **Promotionen følger sit faktum:** sletter planen netop det faktum, slettes promotionen med, og bliver faktummet stående, bliver den stående, og
  intet spærrer. Vagten tillader kun sletningen, når det samme faktum står på den gennemførte sletnings liste som familiens. Andre importers og
  menneskers promotioner opfører sig som før.
- **Ændret beslutning om familier, der bevares på grund af børn.** Først krævede reglen også, at familien selv blev slettet. Er personen ikke offentlig,
  sletter personsletningen allerede familiens fakta, selv om familien bevares (`private.person_purge_familieindhold`), men bindingen til vielsen spærrede
  så stadig med S39b, indtil hele tillægget var fortrudt. Præsenslisterne handler netop om levende forældre, så »Slet helt« ville være lukket for de
  mennesker, der har størst krav på den. Kravet om familien er derfor væk begge steder. Er personen offentlig, bliver vielsen stående hos den anden som før.
  Personsletningens regel gælder også et barn, der ikke er offentligt: slettes barnet helt, forsvinder forældrenes vielse, også den fra tillægget, og
  forældrene og familien bliver stående. Det er projektejerens regel fra 2026-11-20; før spærrede bindingen for den.
- **Datoen i den gemte godkendelse, når den anden part slettes.** Pakken i `reimport_authorization.authorized_elements` bærer vielsens dato. »Slet helt«
  dækkede den kun, når bogpostens egen person blev slettet: elementets nøgle er fortolkningens, og den hører til bogpostens person. Blev den anden part
  slettet, blev datoen stående, og ved bevisarten `persona` også en henvisning til hans eller hendes persona. Den fælles funktion
  `bogtekst_element_noegler` læser derfor nu også `bevis.persona_id`, så elementet hører til begge, som de andre elementer om en familie. En familiebinding
  havde ingen persona i pakken og samme hul. Valget: pakken skal altid nævne den anden parts persona, også ved en familiebinding, og trinnet kræver, at det
  er den, bindingen nævner. Fravalgt: at dækningen selv finder parterne gennem bindingen eller familien. Begge kan være slettet, før datoen skal dækkes, og
  opslaget skulle ske for hvert element i alle kildens godkendelser. Prøvet: hver part for sig og begge efter hinanden, begge veje, med en søgning i alle
  tabeller efter datoen. Tilbage står den kun i bogens egne ord om den, der ikke er slettet, og på vielsen selv, når familien bevares.
- Rettelse af kildeteksten kræver tabet opgjort, og afstemning ændrer alene revisionssporet. Verify kontrollerer de lagrede påstande også efter forældelse.
  B1's fuldt maskerede dato er tilladt i verify, og den er ikke en gældende datobinding.
- P9 og MAAL dækker de samme evidenstabeller og fremmednøgler som faktum. P12 dækker familien og dens medlemmer, P11 personerne og MAAL stedet. De nye
  faktum- og påstandsrækker tilhører transaktionen. Mediegrenen i den generiske polymorftrigger er utilgængelig med en familie som subjekt og NULL som objekt.

Prøver, der bliver røde ved fjernelse af en kontrol:

| Kontrol | Isoleret prøve |
|---|---|
| Låsebevis, kendt nøgle og godkendelse | Direkte kald uden bevis, ukendt UUID og ellers gyldigt element før godkendelse. |
| Lukket payload, typer, obligatoriske felter og heltalsgrænser | Manglende nøgler, fri tekst i hvert af de fire forbudte felter, ekstra felter i underobjekterne, scalars og array, UUID-format, decimal og overløb. |
| S3-oprindelse, post, mål og accepteret version | En anden batch, en støtteobservation fra en anden post, forslag og familie fjernet enkeltvis fra beviset, proposed forslag og en accept med anden versions id. Kørsel 2 prøves både før godkendelse og før genbrugt accept. |
| Afvist, dækket og dublet | Afvisningsdisposition, afvist status, anden disposition, delvist maskeret råværdi, samme forslag i en ny batch og et andet accepteret forslag på samme familie og type. Samme batch forventer samme kvittering og én hændelse. |
| Hændelsen findes på en dublets familie | Vielse og skilsmisse hver for sig, med dublet hos personen (to led), hos ægtefællen og hos begge. Skrives alligevel: dubletten har kun den anden hændelse, er gift med en anden eller er barn i familien, og hver part har et andet ægteskab med vielse. En dublet forbundet med `red_samme_som`: dens familie er i målet, et nyt faktum ændrer kontrolsummen, og en anden forbindelse får 55P03 på familien, medlemskabet, vielsen, en ny påstand og en ny dublet, men ikke på en fremmed familie. |
| Kanoniske identiteter og entydigt par | Hovedperson eller anden identitet fjernet, ukendt persona, samme persona i familie med kun én partner, alias som partner, en anden partner og en dubletfamilie uden for målet. |
| Grundlagets gældende familiebinding | En rigtig binding fra `family_marriage`, ukendt promotion, manglende skrivelinje, ændret tilstandshash og en levende ægtefælle. Persona mangler, er ukendt, er bogpostens egen eller hovedpersonens. |
| Tilladt faktatype og aktiv regel | Eksakt facttype og regel for både vielse og skilsmisse, og afvisning når vielsesreglen er trukket tilbage. Et tilbagetrukket faktum spærrer også. |
| Findes dato eller sted, og er de lovlige? | Kun dato, kun sted, begge, ingen, sted fjernet fra mål og sted fjernet fra databasen, alle afviste datoer i dato-fixturen, ugyldigt datospænd og råværdi over loftet. |
| Privat tekst, revisionsfelter og binding | Eksakt påstand, citation, promotion, konklusion, kvittering og hændelse, manglende støtteside og bindingstjek der afviser. Datoeksemplerne kontrollerer også fejlens DETAIL. |
| Person og øvrige grundrækker | Hele snapshots uden `visning_floruit` før og efter trinnet, efter COMMIT og efter fortrydelse, samt en indsat trigger, der ændrer status på hver af parterne eller den viste titel. Floruit prøves for sig: et afdødt par får den og står i `visning_aendret`, et par med en levende part gør ikke, og fortrydelsen fører den tilbage. |
| Synlighed og personsletning | Gæst, medlem med og uden profil og redaktør læser den udgivne vielse med begge døde og den med en levende part. Hver ægtefælle slettes for sig i rullede prøver, afdød med afdød og levende med afdød; med børn også levende med levende og begge veje, og en person med to familier, hvor kun den ene har tillæggets vielse. Plan og udførelse er enige, intet hænger, den andens oplysninger, de bevarede familier og børnenes medlemskab er uændrede, og verify er grøn. Uændret spærring for almindelig import, et menneske, `tillaeg` uden for skrivelisten, en import uden tillæg og en anden faktatype, også når familien bevares. Vagten afviser direkte sletning og kræver netop det faktum på sletningens liste. |
| Datoen i gemte pakker efter »Slet helt« | Hver sletning ovenfor kræver, at pakkens dato og den slettedes persona er dækket. For begge bevisarter slettes parterne hver for sig og efter hinanden, og hele basen søges igennem efter datoen og den slettedes nummer. |
| OCR, dækning og tekstrettelse | Afvist OCR med ens rækker, uren dato giver brudt binding og rød verify, fuld maske tillades. Tekstrettelse afviser manglende bindingstab og bevarer rækker og gæsteadgang efter afstemning. |
| Kvalifikator, sikkerhed og to tillæg på samme familie | Vielsen (»ca.«, usikker) fra det ene tillæg og skilsmissen (»før«, tvetydig) fra det andet. Det andet rører ikke det førstes rækker. Hvert fortrydes for sig, mens det andet står, og det andets faktum, citation, konklusion og binding er byte for byte de samme; floruit følger det, der er tilbage. Begge ægtefæller slettes helt i alle tre stillinger, også med den fortrudte imports kopier i basen. |
| Rundtur, låse, rettigheder og varighed | To udgivelser med fortrydelse og sammenligning imellem. Låseinventaret gennemgår trinnet, verify kontrollerer krop og EXECUTE, opgraderingsprøven kører blokken to gange, og 200 vielser måles fra lås til COMMIT i en base med 5.000 andre fakta. |

### Opgave 10: Fortrydelse

Både prøvekørslen og den endelige fortrydelse begynder i hver sin friske READ COMMITTED-transaktion med låsekaldet
før autorisation, skjul og skrivning. Programmet prøver igen på `55P03` efter fuld rollback. Fortrydelse med
relationer kræver, at relationen er omfattet af grundlagssummen. Senere relationstrin udvider deres egen gren.

**Rammer i prod:** ingen ny tabel og ingen ændring af rækkefølgen i `import_fortryd_raekkefoelge()`. Blokken `tillaeg-kerne` erstatter elleve fælles funktioner:
fortrydelsens `import_fortryd_beregn` og `import_fortryd_slet_tabel`, importens `red_create_import` og `red_genaabn_import` og sletningens
`bogtekst_import_aaben`, `bogtekst_kontrol`, `bogtekst_laasemaengde`, `bogtekst_valg_proev`, `person_purge_preview_fra_plan`, `person_purge_laasemaengder` og
`red_slet_person_helt_preview`. Den får fire nye hjælpere: `private.tillaeg_kort_fortrudt`, `private.tillaeg_kortkobling`, `private.tillaeg_andres_personaer` og
`private.bogtekst_personaer` (se »Præciseret i bygningen«).
**Tilbage:** de elleve funktioner som før blokken, derefter hjælperne væk (rækkefølgen står i opgave 12).

**Interfaces:** ingen nye til programmet. Et udgivet tillæg fortrydes i én transaktion: `red_tillaeg_laas(id,'fortryd',profiler,NULL,NULL,NULL)` → overgang `import_hide` →
finalize → overgang `import_reverse` → finalize → optælling → `red_tillaeg_afslut`, som kræver `fortrudt`; skjul alene kan derfor ikke gemmes. **Et tillæg,
der kun er forberedt, springer skjul over:** `import_hide` går kun fra `publiceret`, `import_reverse` direkte fra `delvist skrevet`. Forventningen kan først
regnes, når importen er skjult (`import_fortryd_beregn` melder ellers en statusafvigelse). Programmet laver den i en prøvekørsel, der rulles tilbage, og den
endelige autorisation bindes til dens to summer. Det holder kun, fordi et tillæg ikke har publicerede biografier: uden dem er summerne ens hver gang, med dem
aldrig (forprøven i opgave 1). `red_tillaeg_afslut` afviser dem derfor allerede ved udgivelsen (`TILLAEG_BIOGRAFI`).

- [x] Skriv `fortryd_rundtur`: snapshot før tillægget og efter fortrydelsen er ens, også `visning_floruit` (`tests/sql/import-kontrol/sammenlign.sql`),
      bortset fra klasserne skelet og audit. **Forslag, tillægget accepterede, bliver ved med at være accepterede**; de hører til skelettet. Et nyt tillæg på
      de samme forslag går igennem og får `genbrugt`.
- [x] Skriv `fortryd_redaktoer_valgte`: vælger redaktøren tillæggets påstand, spærrer en indgående henvisning; efter valget er flyttet, går det.
- [x] Skriv `fortryd_raekkefoelge`: to tillæg på samme person fortrydes kun i omvendt rækkefølge, når det andet bygger på det første.
- [x] Skriv `fortryd_skjul_alene` (COMMIT afvises), `fortryd_kun_forberedt` (uden skjul; et forsøg på skjul afvises).
- [x] Skriv `frist_egne_raekker`: redaktørens arbejde på et andet faktum hos samme person lukker ikke fristen; arbejde på tillæggets faktum gør.
- [x] Skriv `grundlag_skjul_genudgiv`: grundlaget kan skjules og udgives igen med tillægget oven på; tillæggets oplysninger følger med.
- [x] Skriv `fortryd_grundlag`: efter fortrydelse af tillægget kan importen, der oprettede personerne, også fortrydes. Kortets `creation_import_disposition.person_id`
      fra det fortrudte tillæg spærrer ikke og nulstilles, lige før personen slettes. Et tillæg, der ikke er fortrudt, spærrer med `TILLAEG_FORTRYD_FOERST`.
- [x] Kør `-v gruppe=fortryd`. Efter: `OK tillaeg-kerne: fortryd (18)`. Fejler en prøve, så ret i kernen, ikke i `import_reverse`.

#### Præciseret i bygningen

**Kortets henvisning til personen.** `creation_import_disposition.person_id` beholdes, så længe personen findes. `private.tillaeg_kort_fortrudt(import, kørsel)`
afgør, om et kort må slippe personen: NULL for en almindelig import (som før), ellers sandt, når tillægget er fortrudt, eller kortet hører til en tidligere
kørsel af et genåbnet tillæg.

- `import_fortryd_beregn` melder et kort i et tillæg, der ikke er fortrudt, som `TILLAEG_FORTRYD_FOERST` med tillæggets id, nøgle og antal kort, én linje pr.
  tillæg. Koden står i DETAIL på `IMPORT_FORTRYD_AFVIGELSE` som de andre afvigelser. En almindelig imports kort giver uændret `INDGAAENDE_FK`.
- `import_fortryd_slet_tabel` nulstiller henvisningen i samme transaktion, lige før personerne slettes. Resten af kortet er uændret (princippet fra
  personsletningens `L1b-disposition`). Fangsten `trg_creation_import` er slået fra om netop den ene UPDATE: importkontrollen forbyder ellers at ændre en
  række, en anden import har skrevet, og grundlagets skriveliste skal ikke eje tillæggets kort.
- Et tillæg kræver, at grundlagets frist er lukket. Grundlaget kan derfor først fortrydes, når fristen er åbnet igen; prøven gør det direkte i tabellen.

**To huller i afslutningen, som prøverne fandt.** Begge er lukket i `red_tillaeg_afslut` ved udgivelse:

- Et trin kunne skrive `person.visning_foedt` eller `visning_doed` direkte på et tomt felt. Afslutningen beregner nu visningen forfra for de ændrede personer i en
  deltransaktion, der rulles tilbage, og afviser en forskel med `TILLAEG_VISNING_AENDRET`. Kun de ændrede felter sammenlignes. Var en værdi i cachen
  forældet, før tillægget kom til, kan udgivelsen i sjældne tilfælde afvises; det er den sikre side. En ændret person uden for målet giver `TILLAEG_SKRIVNING_UVENTET`.
- En relation uden påstand kunne udgives, fordi kun påstandens mål blev kontrolleret. Nu giver enhver ny relation `TILLAEG_SKRIVNING_UVENTET`. Et kommende relationstrin
  åbner sin egen gren her. Fortrydelsens mål dækker allerede relationer, og en relation og et faktum med samme id holdes adskilt.

**Hvad fortrydelsen efterlader.** Rundturen sammenligner hver tabel i `public` og `private`. Forskellen er `change_set`, tillæggets egen række i `creation_import`,
`creation_import_batch`, `_write`, `_godkendelse`, `_disposition`, `_fortrydelse`, `_fortrydelse_raekke`, `reimport_authorization`, `_batch` og `_event`, og første gang
de accepterede forslag i `interpretation` og `interpretation_observation`. Anden gang er de to sidste uændrede (`genbrugt`).

**Regler, der er fastholdt med en prøve, ikke ændret:**

| Situation | Udfald |
|---|---|
| Noget ændres mellem prøvekørslen og den endelige kørsel | `IMPORT_FORTRYD_PREVIEW_AENDRET` |
| Fristen er udløbet eller lukket | Afvigelsen `VINDUE_LUKKET` med samme grund som en almindelig import |
| En redaktør lægger en påstand på tillæggets faktum | `INDGAAENDE_POLYMORF`; fristen er stadig åben |
| En redaktør vælger en anden konklusion på tillæggets faktum | `VINDUE_LUKKET` (`fremmed_aendring`) og `INDHOLD_AENDRET` |
| En redaktør ændrer en af tillæggets koblinger | `INDHOLD_AENDRET` |
| »Slet helt« af en person i tillægget | `VINDUE_LUKKET` (`bogtekst_daekket`), `RAEKKE_VAEK` og `INDHOLD_AENDRET` |
| Grundlaget ændres i samme transaktion som fortrydelsen | Afslutningen afviser med `TILLAEG_GRUNDLAG_ROERT` |
| Et vist felt, tillægget ikke leverer, skifter ved fortrydelsen (cachen var forældet) | Afslutningen afviser med `TILLAEG_VISNING_AENDRET`; cachen regnes om, og fortrydelsen prøves igen |
| Den slettede var tillæggets eneste person | Låsekaldet afviser med `TILLAEG_FORTRYD_MAAL_MANGLER` |

Efter »Slet helt« kan tillægget altså ikke længere fortrydes. Er der kort på andre af grundlagets personer i det, kan grundlaget heller ikke.

**»Slet helt« efter et fortrudt tillæg.** Fortrydelsen sletter identiteten, men bogens ord bliver stående. `private.bogtekst_personaer(person)` finder derfor
personens personaer både gennem den godkendte identitet og gennem tillæggets identitetskort. Forhåndsvisning, låsemængde og udførelse bruger den ens,
og kontrollisten læser dens anden halvdel.

- Kortet tæller uanset kørsel og uanset om tillægget er forberedt, udgivet, skjult eller fortrudt. Kun mærkede kilder. En import uden nøglen `tillaeg` tæller aldrig.
- Er grundlaget også fortrudt, er kortets person nulstillet. Så bruges fortrydelsens egen kopi af identiteten (`creation_import_fortrydelse_raekke`), som husker
  personen. Sletningen fjerner derefter kopien som før.
- Den nyeste afgørelse gælder. Er personaen siden godkendt på en anden, afvist af et menneske eller koblet til en anden på et senere kort, dækkes teksten ikke.
  Posten står i stedet på kontrollisten som `rettet_uden_binding`, også hvis navnet ikke længere står i den. Et forslag uden afgørelse ændrer intet.
- **En andens persona er ikke ubundet.** Peger den nyeste kobling på en anden person, der findes, kan personaen ikke vælges i »Slet helt« (`BOGTEKST_BUNDET`),
  heller ikke når tillægget er fortrudt og identiteten væk. Ligner den personen, siger linjen på kontrollisten `anden_profil`: posten hører til en anden profil,
  uden hendes navn, id eller persona. Det enkelte sted i posten kan stadig dækkes; personaen kan ikke. Findes personen ikke længere, eller har et menneske afvist
  koblingen, er personaen ubundet (`ubundet_person`). Reglen om den nyeste kobling står ét sted, `private.tillaeg_kortkobling`, og deles af sletningen, valget og listen.
- Ved `samme_som` følger kortet den person, det nævner, ligesom en identitet gør. Den anden profil skal slettes for sig.
- Et genåbnet tillæg spærrer ikke for »Slet helt«, før den nye kørsel har fået en batch: et tillæg er enten helt udgivet eller helt fortrudt, så der er intet
  halvt at vente på. Fra den første batch er importen åben (`bogtekst_import_aaben`), til den er udgivet eller fortrudt igen. En almindelig import kan gemmes
  halv og er åben, så snart den er genåbnet og har kørt før. Sletning og udgivelse tager den samme ydre importlås først, så den ene venter på den anden:
  kommer udgivelsen først, afvises sletningen med `PURGE_PREVIEW_AENDRET`; kommer sletningen først, afvises det gamle ark med `TILLAEG_MAAL_UGYLDIG`.
- Efter sletningen kan det gamle ark ikke bruges. Vejen til et nyt ark står under opgave 12's runbook-punkter.
- Personaen bliver ikke afgjort `rejected` ved sletningen, for der er ingen identitet at afvise. Teksten er dækket og kan ikke læses ind igen.
- En person uden tillægskort får nøjagtigt samme plan, låsemængde og sum som før.
- **De tre rester er lukket i opgave 12d.** Er personen oprettet igen med et nyt id, er en almindelig import fortrudt, eller er et tillæg fortrudt, før
  identiteterne blev godkendt, ved databasen ikke længere sikkert, hvem posten er om. »Slet helt« dækker stadig intet af den af sig selv, men posten er aldrig
  tavs: findes der et spor, er den en linje på kontrollisten (`tidligere_koblet`), og ellers står den under »Poster uden profil«.

**Genåbning.** `red_genaabn_import` prøver `private.tillaeg_forudsaetning` for et tillæg, før status skiftes. Er grundlaget skjult eller fortrudt, eller er dets
frist ikke registreret som lukket, afvises genåbningen med samme kode som en udgivelse, og tillægget forbliver fortrudt. Grundlaget læses uden lås, for den
næste udgivelse prøver det igen under lås. En almindelig import genåbnes som før.

**`TILLAEG_VISNING_AENDRET`** har `person_id=<id> felt=<feltnavn>` i DETAIL, aldrig indholdet. I afslutningen er det det første felt, i trinnet `faktum` alle de
felter, trinnet ikke måtte ændre. Skriveren `red_apply_reimport_tillaeg` fjerner al anden detalje fra et trin og lader kun netop denne form passere.

**Kort på andres personer.** `import_fortryd_beregn` og `import_fortryd_slet_tabel` finder først kortene på importens egne personer og spørger kun til dem.
Med 20.000 kort på andre personer tager beregningen 0,12 s; uden afgrænsningen tog den 1,11 s, og før blokken 0,11 s.

**Blandede profiler** afvises allerede i `red_create_import` med `TILLAEG_PROFIL_BLANDET`: enten er alle profiler et og samme tillæg, eller ingen er. En almindelig
import har ingen profil med nøglen og er uændret. `import_tillaeg_config` beholder sin kontrol, for en række kan være ældre end reglen.

**Varighed.** `fortryd_varighed` fortryder et tillæg med 137 personer og 800 oplysninger efter ANALYZE, prøvekørsel og endelig kørsel lagt sammen; kravet er 30 s. På GitHub ganges alle kernens tidskrav
med 3 (`TILLAEG_TID_FAKTOR`): samme kode tog 11,7 s og 30,5 s i to kørsler dér, men 18,5-19,2 s i seks kørsler lokalt (28/12). De rigtige krav gælder lokalt og ved generalprøven.
Tiden går til den fælles fortrydelses kontrolsum pr. række, som regnes to gange i hver kørsel i prøven (forventningen og skriveren).

### Opgave 11a: Programmet

**Rammer i prod:** kode, der kun kører ved en import. **Tilbage:** git revert. **Filer:** ret `apply_reimport.R`, `apply_reimport_helpers.R`,
`build_import_manifest.py`, `run_import_chain.py` og deres tests i `.claude/skills/daa-extract/scripts/`; opret samme sted `tillaeg_taelling.sql`,
`tillaeg_forslag.sql`, `tillaeg_pakke.py` og `apply_tillaeg.R`. Prøver: `test_tillaeg_pakke.py`, `tests/testthat/test-apply-tillaeg.R` (attrap),
`test-apply-reimport-kaldsekvens.R` og `tests/sql/test-tillaeg-program.sh` (rigtig base).

**Interfaces:**
- `apply_reimport.R --tillaeg <pakke.json> --pakke-sha256 <sha> --dry-run|--apply [--fortryd] --forventet-maal <fil> [--lokal-kopi]`. Pakken er `{import_id,
  formaal, maal, ark_sha256, tilstand, manifester:[{sti, sha256, preview_sha256, autorisation}], forventet_vaekst}`, i rækkefølge.
- `execute_tillaeg(con, pakke, mode, gateway) -> list(status, taelling)`: én forbindelse, én transaktion. `execute_reimport` deles op, så begge bruger samme
  kerne pr. manifest; vejen for ét manifest er uændret. Efter tidsgrænsen og redaktørens id er `red_tillaeg_laas` det
  **første kald**, med profilerne fra pakkens manifester. Programmet tager ingen lås før det og kalder intet, der gør: heller ikke `advisory_lock`, `authorize`
  eller `red_preflight_reimport_authorization`, som i dag kommer først og tager P3 og P4. De kommer bagefter pr. manifest og venter da ikke.
- `tillaeg_taelling.sql`: som `anon` og som medlem (`SET LOCAL ROLE` og medlemmets claims) tælles personer, fakta, påstande, konklusioner, citationer,
  familier, medlemsrækker, billeder og rækkerne fra `public_person_facts`, `public_family_sources`, `public_person_kreds` og `public_slaegt_familier`, delt i
  nulevende og andre. Før skrivningen og før COMMIT. Væksten er præcis `forventet_vaekst`, og nul for nulevende hos gæsten (`TILLAEG_VAEKST`). Første kontrol
  er, at `current_user` faktisk skiftede.
- Tid: først i transaktionen `SET LOCAL transaction_timeout='60s'` (fra PostgreSQL 17; prod er 17.6, CI 17). Serveren afbryder da selv og slipper låsene, også
  når programmet dør mellem to kald; `statement_timeout` måler kun ét kald. Programmet melder `TILLAEG_TIDSGRAENSE`.
- Optaget lås: giver `red_tillaeg_laas` `TILLAEG_LAAS_OPTAGET`, ruller programmet tilbage, venter 5 s og prøver **hele transaktionen** igen, højst tre
  forsøg i alt, med ny `transaction_timeout` hver gang. Kun den fejl og kun fra det kald, hvor intet er skrevet; samme fejl fra et senere trin, og
  alle andre fejl, stopper straks. Hvert forsøg står i udskriften. Efter det sidste: stop med fejlen, og samme pakke kan køres igen.
- Loft: en pakke med mere end 800 oplysninger (elementer i `faktum` og `vielse` i alle manifester tilsammen) afvises med `TILLAEG_FOR_MANGE_OPLYSNINGER`, før
  programmet åbner en transaktion og dermed før låsekaldet. En større liste deles i flere tillæg med hver sit ark. Loftet hører til målingen i opgave 8.
- Netværk: den rigtige database ligger på en anden maskine, så hvert kald koster en tur. 800 oplysninger er ca. 800 accept og 800 fakta, og med ét kald pr.
  element ville ventetiden alene kunne overskride grænsen (1.600 ture à 30 ms er 48 s), mens låsene holdes. Programmet sender derfor hver batch som én sætning:
  `SELECT x.nr,x.e->>'element',public.red_apply_reimport_tillaeg($1,x.e->>'element',x.e->'payload') FROM jsonb_array_elements($2::jsonb) WITH ORDINALITY x(e,nr)
  ORDER BY x.nr`. Listen er i manifestets rækkefølge og sendes som parameter. Programmet kræver én kvittering pr. element i samme rækkefølge.
  Undersøgt på en lokal base 27/12 med 200 accept og 200 fakta: samlet kald og enkeltkald gav samme kvitteringer felt for felt (kun løbenumre og nye
  uuid'er var andre, og løbenumrene kom i samme orden), samme rækker i basen og samme tid uden netværk. Med en forkert person i element 100 gav begge samme
  fejlkode og samme DETAIL med elementets navn. Forskellen er, at et samlet kald, der fejler, ikke giver kvitteringer for de første 99; det koster intet, for
  hele transaktionen rulles tilbage. `statement_timeout` gælder nu hele batchen og ikke ét element.
- Datoer: serveren prøver kun datogrænsernes form, ikke om de er regnet rigtigt ud af teksten. `build_import_manifest.py` henter derfor hvert forslags værdi og
  regner grænser, kvalifikator og sikkerhed ud igen med eksportens regel, `validate.derive_date_info` (`datolaesning-v1`). Afviger noget fra arket, stopper den med
  `TILLAEG_DATO_AFVIGER` og forslagets nøgle. Den afviser også `between` med kun én grænse og en kvalifikator, der ikke passer til faktatypen: `floruit` på
  fødsel, død, vielse og skilsmisse (`TILLAEG_DATO_KVALIFIKATOR`). Alt sker, før pakken får sin sum, og dermed før nogen lås.
- Hovedomtaler: samme program kontrollerer, at ingen kildeperson med et forslag i pakken har hovedomtaler (`mention_role='primary'`) i to poster. Ellers
  opdages det først på serveren, hvor faktumtrinnet stopper hele udgivelsen med `TILLAEG_FORSLAG_FREMMED`. Programmet melder samme kode med forslagets nøgle.
- Afbrudt forbindelse: læs `red_tillaeg_status` på en ny. `publiceret` (eller `fortrudt`) med samme `ark_sha256` er udført; ellers er intet skrevet, og samme
  pakke kan køres igen. Svarer basen ikke: stop uden nyt forsøg.

- [x] Skriv `forbindelse_afbrudt`: `pg_terminate_backend` før U1, mellem U1 og U2, før COMMIT og lige efter COMMIT; status læses rigtigt i alle fire.
- [x] Skriv `tidsgraense`: programmet sover mellem to kald ud over en kort grænse; serveren afbryder, låsene er væk, og intet er skrevet.
- [x] Skriv `laas_nye_forsoeg`: en anden forbindelse holder `change_set` under de to første forsøg; det tredje lykkes, og basen har præcis ét tillæg. Holdes den
      hele vejen, stopper programmet efter tre forsøg med `TILLAEG_LAAS_OPTAGET`, og intet er skrevet. `TILLAEG_GRUNDLAG_AENDRET` og en optaget lås i et
      senere trin giver intet nyt forsøg.
- [x] Skriv `profiler_foerst` (to manifester med hver sin profil. En anden kørsel holder den andens `daa-reimport`: stop, før P1 er taget. En anden
      forbindelse holder den andens P4: stop straks. Begge er `TILLAEG_LAAS_OPTAGET`, og programmets log viser intet
      låsende kald før `red_tillaeg_laas`), `vaekst_nulevende` (en
      skjult fejl i en læseregel giver `TILLAEG_VAEKST`) og `ét_manifest_uaendret` (eksisterende R-suite).
- [x] Skriv `for_mange_oplysninger`: 801 oplysninger fordelt på to manifester giver `TILLAEG_FOR_MANGE_OPLYSNINGER`, og programmets log viser intet kald til basen;
      800 går videre.
- [x] (**Kravet på 20 s er kun lige opfyldt**, og kun når maskinen har ledig kraft, se »Målt«.) Skriv `samlede_kald`: programmets forbindelse får en kunstig forsinkelse på 30 ms pr. kald. Antallet af kald følger antallet af batches og ikke antallet
      af elementer, og 800 oplysninger er udgivet inden for 20 s målt fra låsekaldet til COMMIT. En fejl i et element midt i listen melder elementets navn, og
      intet er skrevet.
- [x] Skriv `test_tillaeg_manifest` i Python: element- og trinrækkefølge, ingen bogtekst uden for forslagene, samme bytes ved to kørsler.
- [x] Skriv `test_tillaeg_datoer` og `test_tillaeg_hovedomtaler` i Python. En dag, et år, `before`, `after`, `between`, `about` og en usikker læsning går igennem
      med eksportens egne grænser. Hver for sig stopper: en ændret grænse, kvalifikator og sikkerhed, `between` uden den ene grænse og `floruit` på en fødsel, også
      når arket og genberegningen er enige. En person med hovedomtaler i to poster stopper; én hovedomtale og en biomtale i en anden post går igennem.
- [x] Kør `Rscript run-tests.R` og Python-suiten. Før: ukendt flag `--tillaeg`. Efter: grøn, og de nye prøver ovenfor findes i udskriften.

**Præciseret i bygningen:**

*Forløbet fra ark til udgivelse*

1. `tillaeg_forslag.sql` læser importen, forslagene, grundlagets vielsesbindinger på arkets familier og hvad en gæst kan se af målene. Svaret rummer
   bogens ord og gemmes privat.
2. `build_import_manifest.py --tillaeg <ark.json> --forslag <forslag.json> --ud-mappe <ny mappe> [--fortryd]` kontrollerer arket mod forslagene og skriver
   manifesterne og `pakke.json` (mappe 700, filer 600). Arket er `tillaeg-ark-v1`; felterne står øverst i `tillaeg_pakke.py`. Arket kan have
   `profiler: {standard, <trin>}`, når trinene skal køre på hver sin af importens profiler.
3. `apply_reimport.R --tillaeg … --dry-run`. Prøvekørslen udsteder sine egne autorisationer i transaktionen og ruller dem tilbage.
4. Der udstedes én autorisation pr. manifest, hver i sin egen transaktion, og de skrives i pakken (`tillaeg_pakke.med_autorisationer`). De gælder i
   10 minutter. **Udstedelsen hører til opgave 12's prod-værktøj**, for hver af dem kræver et ja; her findes den kun som prøvens `tillaeg_autoriser.R`.
5. `apply_reimport.R --tillaeg … --apply`.

*Valg, der afviger fra teksten ovenfor eller udfylder den*

- `execute_tillaeg(pakke, mode, gateway, sql, tidsgraense_ms)` får ingen `con`: forbindelsen ligger i gatewayen, som i vejen for ét manifest. Den er ét
  forsøg; `koer_tillaeg` har de tre forsøg, pausen og opslaget efter et brud. `run_import_chain.py` er ikke ændret: kæden kører ikke tillæg.
- `--forventet-maal` er **altid** påkrævet ved `--tillaeg`, også ved prøvekørsel, og er her en fil med svaret fra `maal.sql`. Det er det udtrykkelige valg af base.
  Hver ny forbindelse, også efter et brud, skal svare det samme. `--lokal-kopi` afviser desuden, før programmet forbinder, når `PGHOST` ikke er én mappe,
  eller når `PGHOSTADDR`, `PGSERVICE` eller `PGSERVICEFILE` er sat.
- **Serverens fejl læses ét sted** (`tillaeg_led` i `apply_tillaeg.R`). Til og med RPostgres 1.4 er en fejl kun tekst (`ERROR:  …`, `DETAIL:  …`), og SQLSTATE kan kun
  udledes af DETAIL (`sqlstate=`) og PostgreSQL's faste ord. Fra 1.5 har fejlen klassen `RPostgres_error` med felterne `sqlstate`, `detail`, `hint` og `context`, og
  beskeden har punkttegn og måske farver. Begge former giver det samme svar: en kode, en detalje og en art (serverens, programmets, tabt forbindelse eller
  tastaturet). GitHub henter altid den nyeste RPostgres. `tests/sql/import-kontrol/rpostgres-150.R` danner den nye form, så programprøverne kan køre i den
  med `TILLAEG_FEJLFORM=1.5.0`, også hvor den gamle udgave ligger.
- **Kun kendte koder vises.** `tillaeg_koder.R` er listen over de koder, `schema.sql` og programmet selv kan melde. Den dannes af
  `Rscript .claude/skills/daa-extract/scripts/byg_tillaeg_koder.R` fra repo-roden, og en R-prøve er rød, til den er kørt efter en ny kode. En ukendt kode bliver
  `TILLAEG_UKENDT_FEJL`. Af serverens DETAIL vises kun de former, programmet selv danner. Resten står i en fil med rettigheden 600 ved siden af pakken; er
  intet skjult, lægges der ingen fil.
- **RPostgres åbner tavst en ny forbindelse, når den gamle er tabt**, og et COMMIT på den »lykkes« så uden at gemme noget. Efter en fejl, der ikke er serverens
  egen `ERROR`, bliver forbindelsen derfor kun lukket. Opslaget efter bruddet sker på en ny og venter først på importens P0, så den gamle transaktion er
  helt færdig, før status læses (højst tidsgrænsen plus 5 s). Svarer basen ikke, er koden `TILLAEG_STATUS_UKENDT`.
- **Færre ture.** Et kald med parametre koster tre ture over netværket. I et tillæg sættes de korte parametre ind som citerede værdier, og kaldet koster én.
  Elementlisten sendes stadig som parameter. En prøvekørsel med 800 oplysninger koster 107 ture mod 221 før, og en udgivelse 95; antallet følger manifesterne.
- **Medlem** tælles som rollen `authenticated` med et bruger-id uden redaktørrolle. `nulevende` er alle, der ikke er registreret som døde; en familie regnes både som par og
  som helhed, for et dødt pars vielse må ses, selv om et barn lever, men henvisningen til bogen må ikke.
- `forventet_vaekst` regnes af arket og målenes synlighed, aldrig af målingen, og kan ikke kræve vækst om nulevende hos gæsten.
- **Fortrydelsen** har manifesterne `import_hide` og `import_reverse` (kun det sidste, når importen ikke er synlig) og ingen tilstand. `import_reverse` skal have summen fra
  `red_fortryd_import_preview`, som først kan regnes, når importen er skjult. Den er derfor `null` i pakken til prøvekørslen, som skriver den ud; den endelige
  pakke bærer den.
- **Vielsens bevis.** Begge slags bevis nævner den anden parts persona. Ved `familiebinding` skal bindingen være grundlagets egen på familien, personaen skal være den anden
  part i den, og hun eller han skal stå på arkets liste over personer. Ellers stopper `build_import_manifest.py` med `TILLAEG_VIELSE_FAMILIE`.
- **En persona, der allerede er koblet, får intet persontrin**, men står stadig i godkendelsen. Den anden part i en familiebinding er grundlagets persona, og
  persontrinnet tager kun importens egne (`TILLAEG_PERSONA_FREMMED`). Er hun koblet til en anden person end den på arket, stopper pakken med
  `TILLAEG_PERSON_AFVIGER`. Programprøven `familiebinding` kører prøvekørsel, udgivelse og fortrydelse med forslag fra grundlaget og med ny bogtekst.
- **Samme par gift igen.** En familie kan få én vielse og én skilsmisse af et tillæg. Står der to af samme slags på samme familie i arket, stopper
  `build_import_manifest.py` med `TILLAEG_FAKTUM_FINDES` og begge nøgler; den ene skal udelades. Har basen allerede vielsen, også på en dublets
  familie, ved pakken det ikke, og serveren stopper med samme kode i trinnet; så er intet skrevet.
- **En fortrydelse bygges af det ark, importen er udgivet med**, byte for byte: `forslag.json` bærer den godkendte sum (`import.ark_sha256`), og et andet ark stopper med
  `TILLAEG_ARK_FREMMED`. Efter et brud under en fortrydelse afgør importens status alene, om den er gemt.
- **Afbrydelse fra tastaturet** giver altid én linje med en kode: `TILLAEG_AFBRUDT` (intet er skrevet) eller, når basens svar på COMMIT mangler, `TILLAEG_STATUS_UKENDT`
  (læs `red_tillaeg_status`).
- **Begge filer til pakkebyggeren prøves felt for felt**, før noget bruges. En forkert form giver en kode og navnet på listen, aldrig filens egne ord.
- En hovedpersona uden nogen post stopper også (`hovedposter` ≠ 1), som på serveren.
- **En prøvekørsel efterlader** kun brugte løbenumre (skrivelisten, `reimport_event`, faktum, påstand, konklusion og citation). Ingen rækker, heller ikke i `change_set` eller
  blandt autorisationerne.
- **Autorisationer** kan kun udstedes af basens ejer. Som rollen `authenticated` kan programmet derfor kun køre `--apply`; prøvekørslen kører som ejeren.

*Målt*

800 oplysninger på 137 personer (1.738 elementer i fem manifester og udgivelsen) på en delt udviklermaskine med otte kerner, fra låsekaldet til COMMIT:

- **Udgivelse med 30 ms pr. tur: 19,0-19,2 s i fire målinger i træk ved belastning 4-5** og 95 ture. Samme dag med mere samtidigt arbejde 23,4 s ved belastning 5,
  28,9 s ved 7 og 32,4 s ved 8. En prøvekørsel uden forsinkelse tog 18,1-18,6 s i de rolige målinger og 21-37 s ellers; ved belastning 60-70 nåede den den daværende tidsgrænse på 60 s og blev afbrudt uden at have skrevet. Grænsen er nu 180 s (se nederst i listen).
- Fordelingen i målingen på 23,4 s: skrivekaldene 10,9 s, de fire tællinger 5,8 s, de seks batchafslutninger 2,8 s, tillæggets afslutning 0,7 s og netværket 2,9 s.
  Skrivekaldene og afslutningerne er kernens. De 20 s fra opgave 8 var for faktumtrinnet alene.
- Tællingen er gjort billigere med fælles planer (`plan_cache_mode`, ca. 1,75 s til 1,17 s pr. rolle). Bundter på 100, 200 og 400 elementer tager lige lang tid, 800 længere.
- Prøven kræver kun de 20 s med `TILLAEG_KRAEV_TID=1`; ellers skriver den tiden ud. Antallet af kald prøves altid.
- **Tællingen vokser med basen.** Én tælling for én læser, målt i to omgange ved belastning 6-8: 1,4-2,0 s med 2.700 personer, 9.100 fakta og 2 slægtslinjer; 2,2-3,7 s når alle
  personer også er fordelt på 300 linjer; 3,9-6,1 s med 7.600 personer og 29.000 fakta; 4,4-6,6 s med 300 linjer oveni
  (6,4-10,4 s i en omgang ved belastning 9). Der tælles fire gange. Prisen er læsereglerne selv:
  reglen for fakta (`entitet_offentlig`, ca. 16 mikrosekunder pr. faktum) regnes fem gange for hvert faktum, én for fakta, én for påstande, én for konklusioner og to for
  citationer, og én gang mere i `public_slaegt_familier` for de fakta, den læser. `public_person_kreds` koster ca. 5 ms pr. målperson. Det ligger i `schema.sql` og er netop
  det, tællingen skal prøve, så den er ikke gjort mindre. Ved 30.000 fakta bruger de fire tællinger alene omkring 20 s på denne maskine; mål igen, før et
  tillæg skrives i en base af den størrelse.
- **Tidsgrænsen er 180 s siden 31/12** (før 60 s). På en kopi med 14.000 fakta regnede læserne alle koordinater forfra for hver målperson efter skrivningen, fordi de gemte
  var mærket forældede, og prøven ramte 60 s. Programmet lader nu basen bygge dem om før den anden tælling (`tillaeg_koordinater`), og prøven tog 32 s. Prod er 2-3 gange
  langsommere. Prøves af `koordinater` i `tests/sql/test-tillaeg-program.sh`.
- Vil man have luft under de 20 s, er mulighederne at sænke loftet (tiden følger antallet; den største rigtige liste har 416 oplysninger), at lægge den første tælling før
  låsekaldet eller at hæve kravet. Det er ikke afgjort her.

*Prøver, der kun kan køres helt over en lokal socket:* `--lokal-kopi` mod en rigtig kopi. Over TCP i CI prøves i stedet, at en socket foran en TCP-server afvises.

### Opgave 11b: Prøven med to forbindelser

**Rammer i prod:** intet. **Tilbage:** git revert. **Filer:** opret `tests/sql/test-tillaeg-to-sessioner.sh`; ret `ci.yml`.

`test-tillaeg-to-sessioner.sh <præfiks>` følger `tests/sql/test-import-fortryd-to-sessioner.sh`: egne baser, flagfiler, rigtige kald på begge sider, og
udgivelsen kører gennem `apply_reimport.R`. Redaktøren kommer **først** (hun holder sine låse) eller **under** udgivelsen (efter `red_tillaeg_laas`). »Optaget«
betyder straks `TILLAEG_LAAS_OPTAGET` (under 1 s, og intet skrevet) med låsen i parentesen som DETAIL; prøven slipper så redaktøren, før
programmets næste forsøg. Sletningerne har `lock_timeout` 5 s pr. lås, og en udgivelse må vare 30 s; de to celler køres derfor både med en kort udgivelse og
med en, der holdes over 5 s:

| Klasse | Rigtigt kald | Redaktøren først | Under udgivelsen |
|---|---|---|---|
| K1 | `red_set_konklusion` på et faktum i målet | optaget (P7); redaktøren lykkes, og næste forsøg giver `TILLAEG_GRUNDLAG_AENDRET` | redaktøren venter mindst 1 s og lykkes |
| K2 | `red_saet_estate`, et gods i målet | optaget (P1a); redaktøren lykkes, næste forsøg `TILLAEG_GRUNDLAG_AENDRET` | venter og lykkes |
| K2 i vinduet | samme kald, standset mellem rækkelåsen og `change_set` | optaget (P1a), som ovenfor | (samme som K2) |
| K3 | `red_ret_paastand`, en påstand i målet | optaget (P7); redaktøren lykkes, og næste forsøg giver `TILLAEG_GRUNDLAG_AENDRET` | venter og lykkes eller får sin egen »ændret siden«-fejl |
| K3 i vinduet | samme kald, standset mellem rækkelåsen og `change_set` | optaget (MAAL: rækken; P7 er fri); redaktøren lykkes, næste forsøg `TILLAEG_GRUNDLAG_AENDRET` | (samme som K3) |
| K3 har ventet 0,8 s | samme kald; hun holder rækken og venter på P7, som udgivelsen lige har fået | optaget (MAAL: rækken); hun får P7 og lykkes, næste forsøg `TILLAEG_GRUNDLAG_AENDRET` | (samme som K3) |
| Sen P1a | `red_flyt_barn` på et barn i målet, standset efter `begin_change_set` | optaget (P7); hun får P1a og lykkes, næste forsøg `TILLAEG_GRUNDLAG_AENDRET` | (samme som K1) |
| Biografi | `red_revider_publiceret_person_narrative_record` på en post i P6, standset mellem `source_record` og `change_set` | optaget (P6); hun får P7 og lykkes, og næste forsøg går igennem (kontrolsummen dækker ikke biografien) | (samme som K3) |
| K4 | `red_fortryd_change_set` på et sæt i målet | optaget (P1a); fortrydelsen lykkes, næste forsøg `TILLAEG_GRUNDLAG_AENDRET` | venter og lykkes |
| K5 | `red_samme_som` på en målperson | optaget (P2); hun lykkes, næste forsøg `TILLAEG_GRUNDLAG_AENDRET` | venter og lykkes |
| Sletning | `red_slet_person_helt` på en målperson | optaget (P1a); sletningen lykkes, og i næste forsøg er personen ukendt | venter på P1a. Slipper udgivelsen inden 5 s: går videre, og plansummen er ændret, så sletningen stopper. Ellers: 55P03 hos redaktøren, og sletningen har intet skrevet |
| Sletning i vinduet | samme kald, standset mellem P1a og P4 | optaget (P1a); sletningen får P4 og lykkes, og i næste forsøg er personen ukendt | (samme som Sletning) |
| Sletning, mærket kilde | `red_slet_kildetekst` på en post bag tillægget, hvis kilde er mærket | udgivelsen venter på P0 og går så videre på det, der nu står i basen; et dækket forslag stopper den (`accept` prøver værdiens sum) | venter på P0. Slipper udgivelsen inden 5 s: går videre og prøver selv sin forhåndsvisnings sum. Ellers: 55P03 hos redaktøren, og intet er skrevet |
| Tre parter | en import på en anden profil holder P2 og beder om P7; `red_flyt_barn` på et barn i målet holder P7 og beder om P1a | optaget (P2); **begge de andre lykkes**, og næste forsøg giver `TILLAEG_GRUNDLAG_AENDRET` | (samme som K1) |

- [x] Byg først de fire standsepunkter; uden dem rammer prøven aldrig vinduerne, som normalt varer under et millisekund. Kun i testbasen: (a) `begin_change_set`
      får en indpakning, der venter på en test-advisory-lås, før eller efter den rigtige funktion, som
      sessionen har valgt med `app.test_stop_change_set`; (b) en testkopi af `red_tillaeg_laas` sover 0,8 s efter P7; (c) `private.narrative_record_state`
      venter mellem `source_record FOR UPDATE` og sin egen `LOCK TABLE change_set` (standses biografien først ved `begin_change_set`, holder den allerede P7);
      (d) `red_slet_person_helt` venter lige efter P1a. »Tre parter« bruger en testfunktion, der tager importens låse (P0, P3, P4, P2) og efter
      et stop beder om P7.
      Prøven kræver, at redaktøren faktisk venter dér.
- [x] Skriv `to_forbindelser` med de 21 celler (24 efter kontrollen, se nedenfor; 7 × først, 7 × i vinduet, hvoraf »Tre parter« har tre forbindelser, og 7 × under). Kravet for rækker i målet:
      0 × 40P01 i alle sessioner, ventetiden er målt i `pg_stat_activity`, redaktørens værdi står i basen bagefter, og udgivelsen er enten hel eller helt væk.
      En redaktør uden for målet standser den ikke.
- [x] Skriv `tabellaase`. `red_tillaeg_laas` tager 13 tabeller med tabellås ud over `creation_import` og `change_set`: `source_persona_mention`, `source_mention`
      og `source_record_anchor_event` (læselås), `interpretation_promotion`, `source_persona_identity`, `source_persona_identity_event`, `koordinat_foraeldet`,
      `person`, `fact`, `assertion`, `conclusion`, `citation` og `slaegtsnavn_karantaene` (skrivelås). For hver tabel og for både udgivelse og fortrydelse holder en
      anden forbindelse **kun** den tabel: `ACCESS EXCLUSIVE` mod læselåsene, `SHARE` mod skrivelåsene. `SHARE` støder ikke mod rækkelåsenes `ROW SHARE`, så
      det er tabellåsen selv, der prøves. Kravet er `TILLAEG_LAAS_OPTAGET` under 1 s og intet skrevet. Listen læses af funktionens krop, så en ny tabellås uden
      sin egen celle også gør prøven rød. **Vis det:** med hver tabel taget ud af `LOCK TABLE` i en testkopi, én ad gangen, skal prøven blive rød.
- [x] Kør de 7 »under«-celler også mod en **fortrydelse**, der holdes åben efter `red_tillaeg_laas`: redaktøren venter eller får 55P03 som i tabellen, 0 × 40P01, og
      fortrydelsen er enten hel eller helt væk.
- [x] Kør hele turen som rollen `authenticated` (`SET ROLE` og redaktørens claims), i begge formål og på begge sider: låsekald, godkendelse, accept, person, faktum,
      afslutning, `red_tillaeg_status` og fortrydelse. Superbrugeren bygger kun basen og standsepunkterne. Første kontrol i hver session er, at `current_user` er
      `authenticated`, og at rollen ikke er superbruger; ellers skjuler prøven en manglende rettighed eller en forbigået læseregel.
- [x] Skriv `glemt_laas`: en testkopi af et trin rører en række uden for målet, som en redaktør, der har ventet 0,8 s, holder. Kravet er kun, at udgivelsen er
      helt væk, og at redaktøren enten lykkes eller får en fejl, hun kan se. 40P01 er tilladt her og skal stå i udskriften.
- [x] **Én gang, ikke i CI:** kør vinduescellerne med P1a delt og uden `NOWAIT` på P6, P7 og rækkerne, »Sletning i
      vinduet« med P4 før P1a og »Tre parter« med ventetid på P1a og P2 (testkopi). De skal give 40P01. Notér resultatet i
      scriptets hoved. (For `red_flyt_barn`, biografien, sletningen og de tre parter er det set i opgave 1's engangsforsøg.)
- [x] Kør `bash tests/sql/test-tillaeg-to-sessioner.sh lokal_tillaeg`. Forventet: `OK to_forbindelser: 24/24, 0 x 40P01 i målet`,
      `OK tabellaase: 26/26` (13 tabeller, to formål), `OK raekkelaase: 86/86`, `OK advisory: 53/53`, `OK laaseorden: 28/28` og `OK fortrydelse: 8/8`.

**Præciseret i bygningen (28/12):**

- *Filer:* scriptet bygger baserne; driveren er `import-kontrol/tillaeg_to_sessioner.py`, opsætningen `tillaeg-to-sessioner-opsaet.sql` og standsepunkterne
  `tillaeg-to-sessioner-stop.sql`. Hver celle får sin egen base, og fire kører ad gangen (`TILLAEG_SAMTIDIGE`). Standsepunkterne retter funktionernes egen tekst i
  testbasen og fejler, når teksten ikke findes præcis én gang; de sover ikke, men venter på en lås, som prøvens tredje forbindelse holder, til den har målt.
- *K3 i vinduet:* et femte standsepunkt lige efter rækkelåsene i `red_ret_paastand`. Funktionen læser `change_set` (er rettelsen fortrudt?), før den opretter sit
  ændringssæt, og holder så P7 delt til COMMIT. Udgivelsen stopper på **P9** og ikke på MAAL, fordi rettelsen også låser påstandens fortolkning og kildepersonens
  identitet, og dem tager låsekaldet før personens rækker. Under udgivelsen venter hun af samme grund på rækken og ikke på P7.
- *Sletning, redaktøren først:* gælder en målperson, der endnu ikke er knyttet til kilden. Er personen knyttet til den, afviser sletningen selv
  (`PURGE_BLOKERET: aaben_batch`), så længe der er en udstedt autorisation på kilden. Derfor ender *Sletning i vinduet* anderledes end i tabellen: udgivelsen
  stopper på P1a, sletningen går videre, ser autorisationen og stopper uden at skrive, og næste forsøg går igennem.
- *Sletning under udgivelsen:* stopper med `PURGE_LOCKSET_DRIFT`, fordi udgivelsen har knyttet personen til en ny kilde. Under en fortrydelse venter den på P0, ikke P1a.
- *Sletning, mærket kilde:* udgivelsen stopper ved autorisationen (`REIMPORT_WRITER_ELEMENT_NOT_AUTHORIZED`), et skridt før `accept` prøver værdiens sum:
  sletningen dækker også summerne i den udstedte autorisation. Cellen bruger et tillæg uden egen bogtekst; et åbent tillæg med egen tekst spærrer selv for
  sletningen (`BOGTEKST_IMPORT_AABEN`).
- *Uden for målet:* en redaktør, der har åbnet et ændringssæt, holder P7 og standser udgivelsen, også når hendes rettelse ligger uden for målet. Det, der prøves,
  er, at hendes låste rækker ikke gør det.
- *Værnet på 300 ms* skjuler en glemt `NOWAIT`: programmet ville vente kort og alligevel svare optaget. I cellerne med redaktøren først og i låseprøven er det
  derfor hævet i testkopien; at det står lige efter P0, prøves for sig. `laaseorden` (ny) holder låsene bagfra, én mere ad gangen, og kræver, at låsekaldet
  stopper på den nyeste: 14 trin i to formål.
- *Hver lås for sig* (efter den uafhængige kontrol, der viste, at 33 af 57 bevidste fejl i `red_tillaeg_laas` ikke blev fanget): `tabellaase` har fået selskab af
  `raekkelaase` (hver rækkelås) og `advisory` (P0-P4 og P8). Listerne skal svare til funktionens krop, og hver lås holdes af en anden forbindelse med den svageste
  lås, der strider mod den. En ny lås uden linje i listen, en lås uden en række at holde og en lås, der er blevet svagere, gør prøven rød. P3 og udgivelsens P8 er
  delte, og det prøves, at to delte kan leve sammen. P0 prøves for alle kildens profiler. Rækkerne til de tabeller, tillægget ikke selv rammer, står i
  `tillaeg-to-sessioner-laase.sql` og lægges kun i låseprøvens egne kopier.
- *Tre celler mere:* grundlagets række holdt (optaget P1, og næste forsøg går igennem), grundlagets profil holdt (udgivelsen venter på P0 og går igennem i samme
  forsøg) og K4 som det første kald i en ny forbindelse, hvor redaktøren venter på P7 og ikke P1a. Nu 24 celler og 8 fortrydelser.
- *Autorisationen* udstedes én gang i skabelonen. Den gælder én base ved navn og i 10 minutter; hver kopi får sit eget navn og en frist på en time skrevet ind.
- *Personopdateringer i skrivelisten:* en fortrydelse skriver kun en person, hvis visning den ændrer. Har redaktøren i mellemtiden gjort ægteskabet usikkert eller
  fjernet ægtefællen fra familien, er årstallene fra vielsen allerede væk hos hende, og fortrydelsen har én person mindre at skrive. Det er rigtigt.
- *0 × 40P01* tælles af serveren (`pg_stat_database.deadlocks`), for låsekaldet oversætter 40P01 til `TILLAEG_LAAS_OPTAGET`. Hver kørsel laver først én ring med
  vilje og kræver, at tælleren ser den.
- *Engangsforsøget* krævede flere udgaver end den ene, der står ovenfor; de og resultatet står i scriptets hoved.

### Opgave 12: Hele vejen, opgradering og prod-værktøj

**Rammer i prod:** selve DDL'en, efter særskilt ja: blokkene `tillaeg-status` (kan være kørt med 5a), `tillaeg-binding` og `tillaeg-kerne`, hver i én
transaktion. Ingen import. **Tilbage:** `koer-blok.zsh <blok> fortryd-ddl` (gamle kroppe, så gamle rettigheder); den afviser, når et tillæg er skrevet eller
en regel er brugt. **Filer:** opret `tests/sql/test-tillaeg-ende-til-ende.sh`; udvid (oprettet i 5a) `tests/sql/test-tillaeg-upgrade.sh`,
`docs/runbooks/2026-12-26-tillaegskerne-ddl.md` og dens fortryd-fil og `tools/tillaeg-kerne-ddl/` (`koer-blok.zsh`, `foer.sql`, `gaest.sql`, efter
`tools/vielse-synlighed-ddl/`); ret `db-verify.sql` (enheden `tillaeg-kerne`), `ci.yml`, `docs/decisions.md`, `docs/changelog.md`,
`docs/evidensbaseret-genimport/status.md` og `teknisk-maalarkitektur.md`, `docs/database-current-state.md`; efter prod `docs/database-historik.md` med næste
ledige §.

**Interfaces:** `koer-blok.zsh <blok> [--backup | --generalproeve <dump> | --foer | --jeg-mener-det | --efter | fortryd-ddl [--jeg-mener-det]]`. Generalprøven
kræver lokal socket og ryddede `PG*`.

- [x] (Del b; se »Præciseret i bygningen af del b«.) Skriv `ende_til_ende` med to opdigtede tillæg i samme base: ét uden ny bogtekst oven på en grundlagsimport (som 7b) og ét med ny bogtekst, mærket kilde
      og nulevende (som en liste). Forbered, ark, udgiv, læs som gæst og medlem, slet en omtalt persons bogtekst (B1), fortryd det andet. Hele rækketællingen
      før og efter er lig pakken.
- [x] (Del b, for vielser. Skilsmisser foreslås ikke fra listen endnu.) Vis i arket ved hver vielse og skilsmisse **begge ægtefæller, som databasen kender dem, ved siden af bogens ord**: navn, titel, leveår og
      forældre for hver, og familiens øvrige oplysninger (en vielse, skilsmisse eller børn, der findes i forvejen). Har en af de to mere end ét ægteskab i
      databasen, talt med hele `samme_som`-gruppen, skal kortet sige det tydeligt øverst (»gift 2 gange i databasen«) og vise de andre ægtefæller med deres
      vielser, og så er kortet altid et valg for et menneske, aldrig en linje, der godkendes samlet. Grunden: trinnet kræver, at de to er partnere i netop
      én familie, men databasen kan **ikke** opdage, at vielsen skrives på den forkerte af to ægtefæller; begge familier er gyldige. Det kan kun et menneske
      se, og kun når bogens ord og databasens to personer står ved siden af hinanden. Prøv det med en opdigtet person, der er gift to gange, og med en, hvis
      andet ægteskab står på en dublet.
- [x] (Del a; i `test-tillaeg-kerne-upgrade.sh`, som har afløst den. Udgangspunktet står kun i `tools/tillaeg-kerne-ddl/udgangspunkt.sh`.) Udvid `test-tillaeg-upgrade.sh`: byg fra prods SQL (commit'en for seneste §), kør kun de tre blokke to gange, derefter `db-rls.sql` og verify; kataloget
      er lig det friske `schema.sql`. Prøv også, at `tillaeg-kerne` uden en af de to andre stopper med en forståelig fejl.
- [x] (Del a: `docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql`. Kroppe, summer og lister skrives af `synk.py` ud fra prods SQL; alle 42 erstattede
      funktioner er med, ikke kun dem nedenfor.) Skriv fortryd-filen, så opgave 10's fælles funktioner får deres kroppe fra lige før blokken tilbage, **før** hjælperne fjernes:
      `private.import_fortryd_beregn(uuid)`, `private.import_fortryd_slet_tabel(text)`, `public.red_create_import(text,bigint,jsonb)`,
      `public.red_genaabn_import(uuid)`, `private.bogtekst_import_aaben(uuid)`, `private.bogtekst_kontrol(bigint,uuid[],jsonb)`, `private.bogtekst_omfang(uuid[],uuid[],boolean)`, `private.bogtekst_plan(uuid[],uuid[],jsonb)`,
      `private.bogtekst_laasemaengde(bigint,uuid[],uuid[],jsonb)`,
      `private.bogtekst_valg_proev(bigint,uuid[],uuid[],jsonb,uuid[])`, `private.person_purge_preview_fra_plan(bigint,jsonb,jsonb)`, `private.person_purge_laasemaengder(bigint)` og
      `public.red_slet_person_helt_preview(bigint)`. Derefter `DROP FUNCTION` på hjælperne og på `public.red_slet_poster_uden_profil(bigint,text,integer)`; listen skrives af `synk.py` i
      runbookens fil. Verify læser de gamle summer, når de er væk. De øvrige fælles funktioner står i
      `tests/sql/test-tillaeg-kerne-upgrade.sh` (listen `faelles`). Er et tillæg skrevet, må sletningens funktioner ikke rulles tilbage: så findes bogens
      tekst om en nulevende ikke længere efter en fortrydelse.
- [ ] Skriv verify-enheden: triggere, klasser, rettigheder (kun `authenticated` på de fire `red_`-funktioner, intet til `anon`), art-listen, nul rækker i
      `tillaeg_udgivelse`, og for hvert udgivet tillæg: alle egne vielser og skilsmisser har `vaerdi_tekst` og `objekt_id` NULL og en `date_raw`, der er NULL
      eller en ren dato. En opdigtet overtrædelse gør enheden rød.
- [x] (Del a, for `tillaeg-kerne`: alt før mærket for den låsende del tager ingen lås på en tabel, der findes, og kun de fire ventede låse kommer derefter.) Prøv i `test-tillaeg-upgrade.sh`, at ingen af de tre blokke indeholder `DROP TRIGGER` på en tabel, der findes i forvejen, og at de sætninger, der låser
      eksisterende tabeller (`CREATE TRIGGER` på `creation_import`, `ALTER TABLE` på `creation_import_godkendelse` og CHECK-listen på
      `creation_import_disposition`), står efter alle funktioner og nye tabeller.
- [ ] Mål på en kopi, som projektejeren giver adgang til: blokkenes låsetid (højst 1 s for læsere, regnet fra den første sætning, der låser en eksisterende
      tabel, til COMMIT; den lokale tid siger intet om prod, se Global Constraints) og udgivelsens varighed (højst 30 s) med målingen fra
      opgave 8.
- [x] Skriv i runbooken, **hvornår** en udgivelse må køre: når ingen redigerer, og aldrig samtidig med en anden prod-ændring. En redaktør, der gemmer imens,
      venter og kan efter ca. 8 s få en fejl; så gemmer hun igen. `TILLAEG_LAAS_OPTAGET` (efter programmets egne nye forsøg):
      DETAIL siger hvilken lås. Er det `P7`, gemmer eller læser nogen ændringsloggen, en sikkerhedskopi kører, eller databasen rydder selv op i tabellen
      (autovacuum). Luk Redaktionen, vent, til kopien eller oprydningen er færdig (se `pg_stat_activity`), og kør samme pakke igen. `TILLAEG_GRUNDLAG_AENDRET`: nyt ark.
- [x] Skriv i runbooken, at udgivelsen kræver **frisk statistik**: kør `ANALYZE` på `private.interpretation`, `private.interpretation_promotion`,
      `private.source_persona_identity`, `private.creation_import_write`, `private.creation_import_batch`, `public.fact`, `public.assertion`,
      `public.conclusion`, `public.citation`, `public.family` og `public.family_member` efter forslagskørslen og før udgivelsen, uden for udgivelsens
      transaktion. Uden den vælger databasen at læse alle vielser igennem ved hvert bindingstjek (ca. 25 ms pr. kald): 200 vielser tog 17 s mod under 8 s
      med statistik, målt før nøglelæsningen blev hurtigere, og tiden vokser med antallet i anden potens. Udgivelsen kan så ramme tidsgrænsen, mens den
      holder redaktørerne ude.
- [x] Skriv i runbooken, hvad man gør ved en **fejlkobling**: fortryd tillægget først, og kør igen med et nyt ark. Retter en redaktør koblingen i Redaktion,
      har identiteten fået en ny version, og hele tillægget kan ikke længere fortrydes (`INDHOLD_AENDRET`), heller ikke når koblingen sættes tilbage.
- [x] (Opgave 12d.) Tag stilling til de tre kendte rester i opgave 10, **før** den første kilde mærkes som sletbar.
- [x] Skriv i runbooken, hvad man gør, når en person i et fortrudt eller genåbnet tillæg er **slettet helt**. Det gamle ark kan ikke bruges:
      `TILLAEG_MAAL_UGYLDIG` med `personer` i DETAIL, eller `IMPORT_SKREVET_DAEKNING_MANGLER`, hvis den slettede kun er taget ud af målet. Intet er skrevet.
      Vejen til et nyt ark: 1) er tillægget fortrudt, så genåbn det (`red_genaabn_import`); er det allerede genåbnet, så gå videre. 2) Lav arket forfra med
      `red_tillaeg_status`, uden den slettede i målets `personer` og i arkets `personer`. 3) Behold hendes forslag i målets `fortolkninger` og i arkets `antal`, og
      giv hvert af dem en disposition med grunden `afvist`; bogens ord i dem er dækket (`█`). 4) Lad arket godkende igen, for dets sum er en anden, og udgiv det.
      Er **alle** tillæggets personer slettet, er der intet at udgive. Det genåbnede tillæg kan blive stående og spærrer ikke for andre sletninger; vil man lukke
      det, kan et ark, der kun har afvisninger, udgives. Et helt tomt mål afvises med `TILLAEG_MAAL_UGYLDIG`. Er den slettede med i et **udgivet** tillæg, kan
      tillægget ikke længere fortrydes (se tabellen i opgave 10), og der skal intet nyt ark til.
- [ ] Kør alle CI-jobs lokalt: `python3 tools/ci-lokalt/ci_lokalt.py`. Forventet: alle grønne, og de nye skridt findes i loggen, ikke »springer over«.
- [ ] Commit: `test(import): tillægskernen ende til ende` og `chore(db): prod-værktøj til tillægskernen`. Åbn PR som draft med **[MERGE IKKE – prod-DDL
      først]** og »mobil: ikke relevant, fordi kernen ikke ændrer visningen«.
- [ ] I prod, kun efter ja, blok for blok: `--foer`, `--jeg-mener-det`, `--efter`, `get_advisors` (ingen nye fund), så merge.

**Præciseret i bygningen af del b (28/12):**

- *Filer:* prøven bygger baserne; driveren er `import-kontrol/tillaeg_ende_til_ende.py`, opsætningen `tillaeg-ende-til-ende-opsaet.sql`. Grundlagstillægget er
  det, programprøven allerede laver; listen går hele vejen gennem de rigtige programmer fra opdigtet tekst.
- *Kæden:* `presens_forslag.py` (plan, profiler og de fire manifester), `presens_omtaler.sql`, `presens_kendte.sql` (hvem er hvem), `presens_visning.sql`
  (det, siden viser, målet og summen) og `presens_kernark.py` (arket, svarene og `tillaeg-ark-v1`). Kommandoerne står i `/daa-presens` trin 7.
- *Rækketællingen:* alle tabeller i `public` og `private` tælles. Væksten i `public` holdes op mod arket, og hver tabels vækst mod importens egen bogføring.
  En import skriver ikke i `change_event`.
- *Spørgsmål* stilles kun om en titel, der bliver den øverste, en dato, der strider mod vores, og en vielse, hvor en af de to har flere ægteskaber. Resten
  godkendes med ét ja; et nej stopper alt. Begge ægtefæller vises også ved en vielse uden spørgsmål.
- *Beviset for en vielse* er i en liste ægtefællens egen persona (`art: persona`), for hun har sin egen post. `familiebinding` prøves i grundlagstillægget.
- *Krav 9 og 10 (nyt barn, nye personer) er ikke bygget.* En post kan kun få forslag én gang, så nye personer skal skrives i samme import som resten af listen.
  En liste med nye personer må derfor vente på dem. Det rammer ikke Reventlows seks lister: alle 114 personer findes i forvejen (forundersøgelsen, mangel 3).
- *Hullet med ægtefællens fødselsdag og stilling i mandens post* er lukket i opgave 12d; ende-til-ende-prøven sletter hende helt og finder intet igen.

### Opgave 12d: »Slet helt« finder al bogens tekst om personen

**Hullerne.** (1) En liste giver ægtefællen sin egen post med netop hendes stykke, men det samme stykke står i mandens post og blev stående dér. (2) Personen
er oprettet igen med et nyt id. (3) En almindelig import er fortrudt. (4) Et tillæg er fortrudt før godkendelsen. I 2-4 sagde intet, at posten fandtes, når
navnet ikke lignede.

**Stykket i en andens post (`private.bogtekst_stykker`).** Dækkes af sig selv, når alt dette holder: samme læsning af siden, personens egen post ligger inde i en
større, den større er ikke rettet, og ordene er tegn for tegn ens. Kun de tegn dækkes, i posten og dens kopier, efter de regler en klausul allerede følger. Det
sker af sig selv og ikke med et forvalgt punkt, for pladsen er givet af bogen og ikke gættet, og efter sletningen husker intet, hvor stykket stod.
Alt andet er en linje: overlapper posterne kun delvist, er de lige store, er posten rettet, eller afviger ordene, hedder grunden `stykke_i_andens_post`. Den
anden vej gælder reglen ikke: slettes manden, dækkes hele hans post, men hendes egen står. En fortolkning om en anden, hvis hele bevis ligger i stykket, dækkes
ikke, men er en linje (`bygger_paa_stykket`).

**Et spor af personen (arten `spor` i `private.bogtekst_personaer`).** Sporene er en almindelig imports identitetskort, fortrydelsens kopi af identiteten, og et
gammelt id, som en af personens nuværende poster før har været koblet til. Et spor dækker intet; posten er en linje (`tidligere_koblet`), også når navnet ikke
ligner, og vælges som en ubundet person. Har posten fået en profil, eller giver et tillægs kort den til en anden, er den ikke et spor.

**Uden spor: »Poster uden profil«.** Forhåndsvisningen får feltet `poster_uden_profil` med antal pr. bog og en sum af id'erne og de gældende udgaver
(`private.bogtekst_uden_profil`), aldrig navn eller tekst. Feltet er med i det, redaktøren bekræfter: kommer en post til, eller rettes en, skal hun se efter
igen. Posterne hentes for sig, 2.000 ad gangen, når hun åbner afsnittet (`public.red_slet_poster_uden_profil`, kun redaktion), og kun mod den sum, hun har set.
Dialogen henter teksterne 50 ad gangen eller alle, hele, lader hende søge i dem og vælge posten gennem den samme bekræftelse som ellers. Krydset »Jeg har taget
stilling til posterne uden profil« kan først sættes, når listen er åbnet, og kræves, før profilen kan slettes. Det er kun skærmens; det gemmes ikke, og databasen
kræver det ikke. En post falder først ud, når dens gældende tekst er dækket; at omtalen er det, er ikke nok. En regel, der gættede på navne, er fravalgt: den
ville tie, netop når navnet ikke ligner.

**Uændret.** En person uden bogtekst i mærkede kilder har samme plan og låsemængde. Dækningsreglerne og låserækkefølgen er de samme. Er ingen kilde mærket, er
svaret det samme som før. **Summen er ikke uændret,** når der findes poster uden profil i en mærket kilde: de er med i den for alle personer (opgave 12u). En import
af andre kan derfor gøre en åben forhåndsvisning forældet; så hentes den igen.

### Opgave 12u: ingen ord om personen må stå uset

Den uafhængige kontrol af 12d viste, at tekst kunne blive stående, uden at redaktøren fik den at se. Reglen er nu: efter »Slet helt« må ingen ord om personen
stå, uden at redaktøren har set stedet og selv valgt at lade det stå, og intet om en anden slettes uden valg.

- **En rettet post** hos den anden bliver på listen, til hele posten er dækket; at navnet eller en klausul er dækket, er ikke nok. Redaktøren læser hele teksten
  og kan dække et sted, et stykke, hun selv markerer, eller hele posten.
- **Dækningen kræver svar** (`skal_besvares`, `private.bogtekst_skal_besvares`). Vælges en kildeperson, en post eller et sted, giver forhåndsvisningen de linjer,
  der ikke allerede står på personens egen kontrolliste uden valget, hver med en nøgle. Bagefter husker intet dem. Svaret »lad den stå« sendes i `p_fund` som
  `{"staar":<nøgle>}`, dækker intet, og mangler ét, afviser databasen med `BOGTEKST_MANGLER_SVAR`. Et stykke i en andens post, det, der bygger på det, og en anden
  læsning kræver altid svar, når en kildeperson uden profil eller en hel post er valgt. Reglen fejler lukket: kan det ikke afgøres, om en linje kommer igen,
  kræves svaret. Den første udgave regnede »bagefter« med den fulde plan, og så kunne en ubundet person og en hændelse uden plads forsvinde uset.
- **Opgave 12y: reglen gælder alle veje.** Dækkes et navn, søgningen bygger på, kan en linje i en helt anden post forsvinde. Kravet om svar omfatter nu også linjer, der stod på listen i
  forvejen, og et net (`private.bogtekst_net_foer`, `private.bogtekst_net_brudt`) regner listen igen efter dækningen og ruller alt tilbage med `BOGTEKST_LINJE_TABT`, hvis en linje er
  væk uden dækning og uden svar. Prøverne `r_reglen_*` i `test-bogtekst.sql` kører hvert valg for sig og efterprøver reglen med deres egen beregning.
- **Opgave 13a: rettede poster og falske afvisninger.** Er et stykkes plads ukendt, er alle gældende fortolkninger om andre, der bygger på posten, på listen (`bygger_paa_stykket`), også fra den anden læsning.
  »Dæk hele posten« afvises ikke mere, når en ukoblet kildeperson i den er dækket helt. `r_reglen_*` måler også falske afvisninger: med alle krævede svar må en dækning aldrig ende i `BOGTEKST_LINJE_TABT`.
- **To læsninger af samme side,** hvor stykket kun står i den ene: den anden er en linje (`anden_laesning`), også uden navn.
- **Låsene:** skriverlåsen tages også for de kilder, der kun har et spor af personen (`spor`) eller en kobling, der siden er afgjort anderledes (`anden`).

**Kendte rester.** (a) En læsefejl, der kun findes i den ene af de to poster, giver en linje og ikke en dækning. (b) »Lad den stå« gemmes ikke; svaret gælder den ene
dækning og den åbne dialog.

## Hvad kernen kræver af B4 (forslag fra listen)

1. Private forslagsbatches gennem de eksisterende operationer, på en mærket kilde og med eksportens `udelad.json` efterprøvet.
2. For hver oplysning én fortolkning med prædikat fra profilens liste, en støttende klausul med bogens sidetal og **listens hovedperson** som persona. Et
   forslag med rollen `other` får ingen persona og kan ikke bindes.
3. **Datoen som sin egen, hele værdi** (»4. maj 1712«) og stedet for sig (`mention.place`). Skriveren af forslag kræver kun en tekst, der ikke er tom, og
   klausuler, der findes; værdien må altså gerne være en del af klausulen. Så venter listernes datoer ikke på 7b's gren for dato med sted. Fødested og
   dåbssogn, som specen vil have som tekst i påstanden, gør; indtil da viser arket stedet som »skrives ikke«.
4. Vielser som objekt med `raw`, hvor dato og sted gerne står i ét stykke, og positioner i netop den tekst. Et sted, der skal med, er slået op på forhånd
   (`sted_id`, også i `p_maal.steder`).
5. En persona for ægtefællen, hvis vielsen skal med; ellers dispositionen `ingen_familie_med_begge`. Har en af de to flere ægteskaber i databasen, skal et
   menneske have valgt familien på kortet (opgave 12): databasen kan ikke se, at det er den forkerte.
6. Antal pr. prædikat og antal vielser talt af eksporten selv, ikke af forslagene. `aegteskab_markoerer` overser i dag 19 af 187 vielser i den sammenligning,
   Del B nævner.
7. Ingen bopæl, ingen `relation.parent` og ingen udeladt person, heller ikke i den støttende klausul.
8. Et ark, der for hver oplysning har valgt udfald, målets id og, hvor flere fakta er mulige, et svar fra et menneske. En post kan kun få forslag én gang
   (`REIMPORT_WRITER_INTERPRETATION_PROPOSAL_EXISTS`), medmindre dens tekst rettes.
9. **Et nyt barn i en familie:** familiens øvrige børn skal alle stå i `p_maal.personer`, og trinnet, der opretter barnet, afviser ellers. Kontrolsummen ser
   kun børnenes medlemsrækker, ikke deres navne. Har en redaktør imens navngivet et navnløst barn, ville det samme barn ellers blive oprettet to gange.
10. **Nye personer:** dubletsøgningen gentages af trinnet, når personen skrives. For en person uden familiebånd kan summen ikke se, at nogen har oprettet den
    samme imens. Medlemskab af linje og slægt vurderes også igen dér; de er ikke med i summen.
11. **Den, en person er genkendt på:** ægtefællen, forælderen, barnet, godset, organisationen eller stedet skal selv stå i `p_maal`. Kontrolsummen ser ellers kun
    rækken imellem dem, ikke en rettelse af den andens navn.

## Afgjort af projektejeren

1. **Ville et tillæg ændre den titel, læseren ser øverst, får redaktøren et kort hver gang** (2026-12-26). Det kan ske, når en liste giver en person en
   adelstitel, som siden ikke kender. Redaktøren siger ja eller nej til hver enkelt, og kun de godkendte må ændre visningen (`maa_aendre_visning` i trinnet
   `faktum`, opgave 8). En titel uden et ja stopper udgivelsen.

## Det har jeg ikke efterprøvet

- Ud over opgave 1 er ingen prøve kørt og ingen database brugt. Resten er læst i koden på main, `bardenfleth` og `b1`.
- Opgave 1's lister er læst af teksten i `schema.sql`; hvad metoden ikke kan se, står i scriptets hoved. Engangsforsøget brugte en efterligning af
  `red_tillaeg_laas` til og med P7, ikke P8 og rækkelåsene P9-P13, og efterligninger af de andre importers låse, på en lille base.
- At de to importprogrammer, der bruger P0, tager den før alle andre låse, er læst i `apply_reimport_helpers.R` og
  `reverse_reimport_legacy_migration_helpers.R`; `laase_inventar` ser kun databasens funktioner.
- En import startet uden om programmet tager ikke `daa-reimport` og kan give 40P01 mod et tillæg på samme profil. Det er den samme kendte undtagelse som i dag:
  importer startes kun gennem programmet.
- De øvrige advisory-låse, trinene tager efter P7, er kun læst. For kernens trin er det `daa-fact-create`, som kun importen bruger, og `daa-koordinat-genopbyg`,
  som tages som forsøg. **7b's trin `relation` skal selv se på** `daa-postmarkering` og på `daa-embede`, `daa-gods-kopi` og `daa-gods-hoerer-under`, som fire
  redaktørfunktioner holder, før de åbner `change_set`.
- Hvor ofte P7 med `NOWAIT` bliver afvist i prod af læsere af ændringsloggen eller databasens egen oprydning, og om tre forsøg med 5 s pause er nok.
- `private.er_kun_dato` er prøvet på formerne »4. maj 1712«, »15. okt. 1712«, »26. febr. 1712«, »1712«, »ca. 1510« og »før 1473«: alle godkendt. »15. oktbr.«,
  »4. novbr.« og en dato med sted afvises. En umulig dato (»32. maj«) godkendes som tekst; det er datolæsningen (`date_min`/`date_max`), der skal afvise
  den. Hvor mange af 7b's gemte datoer den afviser, er ikke talt.
- At flere autorisationer, batches og en tom `app.change_set_id` kan leve i samme transaktion gennem R-programmet. Prøverne i
  `praesenslister-forundersoegelse/proever/` viser det i ren SQL, uden påstande på kendte personer og med P1a delt.
- At `import_activate` kan køre for en import helt uden nye personer. Koden har ingen fejl for det, men ingen prøve viser det.
- At `SET LOCAL transaction_timeout` virker gennem Supabase' pooler, og varigheden på
  en base i prods størrelse.
- Tekstrettelsens Python-del med en vielse (SQL-delen er læst til bunds), og hvor mange af 7b's par `vielse` kan bruges på.
- At B1's dækning lader `char_from`/`char_to` stå i gemte
  autorisationer med kernens payload. Nøglerne står på listen `bogtekst_behold_noegler`.
